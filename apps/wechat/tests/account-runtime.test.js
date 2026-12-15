import {it,expect,vi,afterEach} from 'vitest';
import fs from 'node:fs';
import vm from 'node:vm';
import {buildSync} from 'esbuild';
import {accountWx} from './helpers/account-fixture.js';
import {createPlatform} from '../src/lib/platform.js';
const A='a'.repeat(64),B='b'.repeat(64);
const appCode=buildSync({entryPoints:['src/app.js'],bundle:true,write:false,format:'cjs',platform:'browser',target:'es2018',define:{__WECHAT_API_URL__:JSON.stringify('https://login.example.com/api/rent-room')}}).outputFiles[0].text;
afterEach(()=>vi.useRealTimers());
function harness(m=accountWx()){
  let app,page;const context=vm.createContext({wx:m.wx,App:value=>{app=value;},Page:value=>{page=value;},getApp:()=>app,console,setTimeout,clearTimeout});
  const launch=()=>{vm.runInContext(appCode,context);app.onLaunch();return app;};launch();
  return {m,context,get app(){return app;},launch,page(name){vm.runInContext(fs.readFileSync(`dist/pages/${name}/index.js`,'utf8'),context);page.data=JSON.parse(JSON.stringify(page.data));page.setData=function(values,done){Object.assign(this.data,values);done?.();};page.createSelectorQuery=()=>{const q={select:()=>q,selectViewport:()=>q,boundingClientRect:()=>q,scrollOffset:()=>q,exec:cb=>cb([{left:20,top:50,width:350,height:60},{height:250},{scrollTop:0}])};return q;};return page;}};
}
const loginMaskVisible=()=>fs.readFileSync('dist/pages/home/index.wxml','utf8').includes('login-mask');
it('creates a local free store without requesting identity before an explicit login',async()=>{
  const h=harness(),p=h.page('home');h.app.onShow();p.onLoad();p.onShow();
  expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(2);expect(h.m.calls.every(c=>c.url?.endsWith('/catalog'))).toBe(true);expect(p.data.accountReady).toBe(true);
  await h.app.auth.login();expect(h.app.auth.isAuthenticated()).toBe(true);expect(p.data.accountReady).toBe(true);expect(p.data.houses).toEqual([]);expect(h.m.routes.filter(url=>url!=='/pages/welcome/index')).toEqual([]);
  expect(h.m.calls.find(c=>c.url?.endsWith('/session'))).toEqual({url:'https://login.example.com/api/rent-room/session',method:'POST',data:{code:'test-one-time-code'}});
});


it('shows failure and prevents duplicate login while retaining free local access',async()=>{
  const h=harness(),p=h.page('home');p.onLoad();let reject;h.m.respond(()=>new Promise((_,r)=>{reject=r;}));
  const first=h.app.auth.login(),duplicate=h.app.auth.login();for(let n=0;!reject&&n<20;n++)await Promise.resolve();expect(reject).toBeTypeOf('function');expect(h.m.calls.filter(c=>c.url)).toHaveLength(1);reject(Error('网络不可用'));await Promise.all([first,duplicate]);
  expect(h.app.auth.snapshot().error).toContain('网络');expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(2);h.m.respond(null);await h.app.auth.login();expect(h.app.service).toBeTruthy();
});
it('times out a hanging login and ignores its late result',async()=>{
  vi.useFakeTimers();const h=harness();let resolve;h.m.respond(()=>new Promise(r=>{resolve=r;}));const login=h.app.auth.login();
  await vi.advanceTimersByTimeAsync(15001);expect(await login).toBe(false);resolve({statusCode:200,data:{account:A,token:'t'.repeat(43),packs:0,limit:1}});await Promise.resolve();
  expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(2);expect(h.app.auth.snapshot().error).toContain('超时');
});
it('restores only after checking the current WeChat identity and separates two accounts',async()=>{
  const h=harness();await h.app.auth.login();const id=await h.app.service.createHouse('仅 A 可见'),aRoot=h.app.service.root;
  h.launch();expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(1);h.app.onShow();await h.app.auth.ready;expect(h.app.service.store.house(id)).toBeTruthy();
  h.m.identity(B);h.launch();h.app.onShow();expect(h.app.service).toBeNull();await h.app.auth.ready;expect(h.app.service.store.get().houses).toEqual([]);expect(h.app.service.root).not.toBe(aRoot);
  h.m.identity(A);h.launch();h.app.onShow();await h.app.auth.ready;expect(h.app.service.store.house(id).name).toBe('仅 A 可见');
});
it('logout keeps local data, clears pending imports and requires another login',async()=>{
  const h=harness();await h.app.auth.login();const old=h.app.service,id=await old.createHouse('保留');h.app.pendingImport={houses:[]};
  const p=h.page('settings');p.onLoad();p.onShow();await p.logout();
  expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(1);expect(h.app.pendingImport).toBeNull();expect(()=>old.store.get()).toThrow('登录');
  h.launch();h.app.onShow();await h.app.auth.ready;expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(1);await h.app.auth.login();expect(h.app.service.store.house(id)).toBeTruthy();
});
it('keeps unsaved input and the session when logout cannot save',async()=>{
  const h=harness();await h.app.auth.login();const id=await h.app.service.createHouse('未保存');h.m.failDisk(true);
  expect(()=>h.app.auth.logout()).toThrow('保存失败');expect(h.app.service.store.house(id)).toBeTruthy();
});
it('automatically keeps legacy records and backups without an ownership dialog',async()=>{
  const m=accountWx(),old=createPlatform(m.wx),id=await old.createHouse('旧记录'),before=m.disk.get(old.root+'/state.json'),h=harness(m);
  expect(await h.app.auth.login()).toBe(true);expect(h.app.service.store.house(id)).toBeTruthy();
  expect(m.calls.some(c=>c.modal)).toBe(false);expect(m.disk.get(old.root+'/before-login-state.json')).toBe(before);
  expect(JSON.parse(m.disk.get(old.root+'/account-owner.json')).accountId).toBe(A);
  h.app.auth.logout();m.identity(B);await h.app.auth.login();expect(h.app.service.store.get().houses).toEqual([]);
  h.app.auth.logout();m.identity(A);await h.app.auth.login();expect(h.app.service.store.house(id).name).toBe('旧记录');
});
it('leaves unowned records intact when identity or backup creation fails',async()=>{
  const m=accountWx(),old=createPlatform(m.wx);await old.createHouse('旧记录');
  const before=m.disk.get(old.root+'/state.json'),h=harness(m);
  m.identity('invalid');expect(await h.app.auth.login()).toBe(false);
  expect(m.disk.has(old.root+'/account-owner.json')).toBe(false);
  m.identity(A);m.failDisk(true);expect(await h.app.auth.login()).toBe(false);
  expect(m.disk.has(old.root+'/account-owner.json')).toBe(false);expect(m.disk.get(old.root+'/state.json')).toBe(before);
  m.failDisk(false);expect(await h.app.auth.login()).toBe(true);expect(h.app.service.store.get().houses[0].name).toBe('旧记录');
});
it('does not accept a malformed identity or a late login after logout',async()=>{
  const h=harness();h.m.identity('../bad');expect(await h.app.auth.login()).toBe(false);expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(2);
  let resolve;h.m.respond(()=>new Promise(r=>{resolve=r;}));const login=h.app.auth.login();await Promise.resolve();await Promise.resolve();h.app.auth.logout();resolve({statusCode:200,data:{account:A,token:'t'.repeat(43),packs:0,limit:1}});await login;expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(2);
});
it('blocks stale page events after an explicit account change',async()=>{
  const h=harness();await h.app.auth.login();const p=h.page('archive');p.onLoad();p.onShow();p.onHide();h.m.identity(B);h.app.auth.login();
  await h.app.auth.ready;await p.onShow();expect(p.data.accountReady).toBe(false);p.refresh();expect(h.app.service.store.get().houses).toEqual([]);expect(h.m.routes.at(-1)).toBe('/pages/home/index');
});
it('preserves an import preview across successful same-account verification',async()=>{
  const h=harness();await h.app.auth.login();const pending={houses:[{id:'fixture'}]};h.app.pendingImport=pending;
  h.app.onShow();await h.app.auth.ready;expect(h.app.pendingImport).toBe(pending);
  h.m.identity(B);h.app.auth.login();await h.app.auth.ready;expect(h.app.pendingImport).toBeNull();
});
it('keeps account files private and offers free recording when remembered verification fails',async()=>{
  const h=harness();await h.app.auth.login();await h.app.service.createHouse('保留');const bytes=h.m.disk.get(h.app.service.root+'/state.json');
  h.m.respond(()=>Promise.reject(Error('连接失败')));h.launch();h.app.onShow();await h.app.auth.ready;
  expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(1);expect([...h.m.disk.values()]).toContain(bytes);
});
it('missing backend configuration blocks login while allowing local recording',async()=>{
  let app;const m=accountWx(),code=buildSync({entryPoints:['src/app.js'],bundle:true,write:false,format:'cjs',platform:'browser',define:{__WECHAT_API_URL__:'""'}}).outputFiles[0].text;
  vm.runInNewContext(code,{wx:m.wx,App:value=>{app=value;},setTimeout,clearTimeout});app.onLaunch();
  expect(await app.auth.login()).toBe(false);expect(app.auth.isAuthenticated()).toBe(false);expect(app.service).toBeTruthy();expect(m.calls).toEqual([]);
});
it('keeps a foreground return from photo/file pickers within the authenticated session',async()=>{
  const h=harness();await h.app.auth.login();const service=h.app.service;let callback;
  h.m.wx.chooseMedia=options=>{callback=options.success;};
  const media=service.api('chooseMedia');h.app.onHide();h.app.onShow();
  expect(h.app.service).toBe(service);callback({tempFiles:[]});expect(await media).toEqual({tempFiles:[]});
});
it('never calls the backend when WeChat does not issue a login code',async()=>{
  for(const mode of ['cancel','empty']){
    const h=harness();h.m.wx.login=options=>mode==='cancel'?options.fail({errMsg:'cancel'}):options.success({});
    expect(await h.app.auth.login()).toBe(false);expect(h.m.calls.some(c=>c.url)).toBe(false);expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(2);
  }
});
it('rejects backend errors even if their body contains an account identifier',async()=>{
  for(const statusCode of [401,403,429,500]){
    const h=harness();h.m.respond(()=>Promise.resolve({statusCode,data:{account:A,token:'t'.repeat(43),packs:0,limit:1}}));
    expect(await h.app.auth.login()).toBe(false);expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(2);
  }
});

it('uses one authenticated session for local records and server entitlements',async()=>{
  const h=harness();h.m.packs(1);await h.app.auth.login();
  expect(h.app.service.store.capacity().limit).toBe(11);
  const credentials=[];h.m.respond(options=>{credentials.push(options.header.Authorization);return h.m.defaultResponse(options);});
  await h.app.service.billing.refresh();
  expect(h.m.calls.filter(c=>c.login)).toHaveLength(1);
  expect(credentials.filter(Boolean)).toEqual(['Bearer token-'+A]);
  expect(JSON.stringify(h.app.auth.snapshot())).not.toContain('token-');
  expect([...h.m.disk.values()].join('')).not.toContain('token-');
});
it('paid capacity and pending input never leak across accounts',async()=>{
  const h=harness();h.m.packs(1);await h.app.auth.login();const old=h.app.service;
  await old.createHouse('A1');await old.createHouse('A2');await old.createHouse('A3');h.app.pendingHouseName='A 的草稿';
  h.app.auth.logout();expect(h.app.pendingHouseName).toBe('');h.m.identity(B);h.m.packs(0);await h.app.auth.login();
  expect(h.app.service.store.capacity()).toMatchObject({used:0,limit:1});
  expect(h.app.service.root).not.toBe(old.root);
  await expect(old.billing.refresh()).rejects.toThrow('登录');
  await h.app.service.createHouse('B1');await expect(h.app.service.createHouse('B2')).rejects.toThrow();
});
it('expired bearer tokens return to login without erasing saved records or starting another identity flow',async()=>{
  const h=harness();await h.app.auth.login();const service=h.app.service,id=await service.createHouse('保留');
  h.m.respond(options=>({statusCode:options.url.endsWith('/catalog')?200:401,data:{available:false}}));
  await expect(service.billing.refresh()).rejects.toThrow('登录已过期');
  expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(1);expect(h.m.routes.at(-1)).toBe('/pages/home/index');
  expect(h.m.calls.filter(c=>c.login)).toHaveLength(1);
  h.m.respond(null);await h.app.auth.login();expect(h.app.service.store.house(id)).toBeTruthy();
});
it('rejects a login response without a valid token or consistent capacity',async()=>{
  for(const data of [{account:A,packs:0,limit:1},{account:A,token:'t'.repeat(43),packs:1,limit:1},{account:A,token:'t'.repeat(43),packs:-1,limit:-8}]){
    const h=harness();h.m.respond(()=>({statusCode:200,data}));expect(await h.app.auth.login()).toBe(false);expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(2);
  }
});
it('ignores entitlement responses that finish after logout',async()=>{
  const h=harness();await h.app.auth.login();const old=h.app.service;let release;
  h.m.respond(options=>options.url.endsWith('/catalog')?{statusCode:200,data:{available:false}}:new Promise(resolve=>{release=resolve;}));
  const refresh=old.billing.refresh();while(!release)await Promise.resolve();h.app.auth.logout();
  release({statusCode:200,data:{packs:99}});await expect(refresh).rejects.toThrow('登录状态已变化');
  expect(old.billing.snapshot().packs).toBe(0);expect(h.app.auth.isAuthenticated()).toBe(false);expect(h.app.service.store.capacity().limit).toBe(1);
});

it('removes old home data immediately and renders only the newly authenticated account',async()=>{
  const h=harness();await h.app.auth.login();await h.app.service.createHouse('A 的记录');
  const p=h.page('home');p.onLoad();p.onShow();expect(p.data.houses[0].name).toBe('A 的记录');
  p.search({detail:{value:'A'}});h.app.auth.logout();
  expect(p.data).toMatchObject({accountReady:true,houses:[],query:'',pending:false});expect(h.m.tabBarVisible).toBe(true);
  expect(h.app.service.store.get().houses).toEqual([]);
  h.m.identity(B);await h.app.auth.login();expect(p.data).toMatchObject({accountReady:true,houses:[]});expect(h.m.tabBarVisible).toBe(true);
  await h.app.service.createHouse('B 的记录');p.onHide();p.onShow();expect(p.data.houses[0].name).toBe('B 的记录');
});
it('does not change another page tab bar and unsubscribes when home is destroyed',async()=>{
  const h=harness();await h.app.auth.login();const p=h.page('home');p.onLoad();p.onShow();p.onHide();
  h.app.auth.logout();expect(h.m.tabBarVisible).toBe(true);p.onShow();expect(h.m.tabBarVisible).toBe(true);
  p.onUnload();const before=JSON.stringify(p.data);await h.app.auth.login();expect(JSON.stringify(p.data)).toBe(before);
});

it('keeps authenticated content during repeated house navigation instead of showing the login sheet',async()=>{
  const h=harness();h.m.wx.navigateTo=options=>h.m.routes.push(options.url);
  await h.app.auth.login();h.app.service.store.change(s=>{s.xiaoda.setup='done';s.xiaoda.tutorialStep=0;s.xiaoda.feedback='done';});const id=await h.app.service.createHouse('连续查看的房源');
  const home=h.page('home');home.onLoad();home.onShow();
  for(let n=0;n<3;n++){
    home.open({currentTarget:{dataset:{id}}});home.onHide();
    expect(home.data.accountReady).toBe(true);expect(home.data.houses[0].id).toBe(id);
    const detail=h.page('detail');detail.onLoad({id});detail.onShow();
    expect(detail.data.house.id).toBe(id);expect(detail.data.accountReady).toBe(true);
    detail.setData({noteKeyboardHeight:300});detail.onHide();
    expect(detail.data.accountReady).toBe(true);expect(detail.data.house.id).toBe(id);
    expect(detail.data.noteKeyboardHeight).toBe(0);expect(detail.coachHidden).toBe(true);
    detail.onUnload();home.onShow();expect(home.data.accountReady).toBe(true);
  }
  expect(h.m.routes).toEqual(Array(3).fill('/pages/detail/index?id='+id));
  expect(h.m.calls.filter(c=>c.login)).toHaveLength(1);home.onUnload();
});
it('keeps hidden home authenticated on session notifications but clears it on real logout',async()=>{
  const h=harness();await h.app.auth.login();const id=await h.app.service.createHouse('保留的记录');
  const home=h.page('home');home.onLoad();home.onShow();home.onHide();
  home.renderSession(h.app.auth.snapshot());
  expect(home.data.accountReady).toBe(true);expect(home.data.houses[0].id).toBe(id);
  h.app.auth.logout();expect(home.data).toMatchObject({accountReady:true,houses:[]});
  expect(h.app.service.store.house(id)).toBeUndefined();home.onUnload();
});
it('still hides a protected page when its account is no longer authenticated',async()=>{
  const h=harness();await h.app.auth.login();const page=h.page('archive');page.onLoad();page.onShow();
  h.app.auth.logout();page.onHide();expect(page.data.accountReady).toBe(false);page.onUnload();
});

it('does not put a login sheet in the initial home frame before determining its session',async()=>{
  const h=harness(),home=h.page('home');expect(loginMaskVisible(home.data)).toBe(false);
  home.onLoad();home.onShow();expect(loginMaskVisible(home.data)).toBe(false);
  await h.app.auth.login();expect(loginMaskVisible(home.data)).toBe(false);home.onUnload();
  const restored=h.page('home');expect(loginMaskVisible(restored.data)).toBe(false);
  restored.onLoad();restored.onShow();expect(loginMaskVisible(restored.data)).toBe(false);restored.onUnload();
});


it('saves a nickname only after the WeChat review passes and restores rejected or empty edits',async()=>{
 const h=harness();h.m.wx.canIUse=()=>true;await h.app.auth.login();const p=h.page('settings');p.onLoad();p.onShow();
 p.nicknameChanged({detail:{value:'小林'}});expect(h.app.service.profile.read().nickname).toBe('');
 await p.nicknameReviewed({detail:{pass:true}});expect(p.data.profile.nickname).toBe('小林');
 p.nicknameChanged({detail:{value:'未通过昵称'}});p.nicknameReviewed({detail:{pass:false}});expect(p.data.profile.nickname).toBe('小林');
 p.nicknameChanged({detail:{value:''}});await p.nicknameReviewed({detail:{pass:true}});expect(p.data.profile.nickname).toBe('小林');
 const reopened=h.page('settings');reopened.onLoad();reopened.onShow();expect(reopened.data.profile.nickname).toBe('小林');
});
it('persists the chosen avatar, supports old nickname controls and keeps prior data when saving fails',async()=>{
 const h=harness();h.m.wx.canIUse=()=>false;await h.app.auth.login();const p=h.page('settings');p.onLoad();p.onShow();
 h.m.disk.set('/temporary/avatar','image-bytes');await p.chooseAvatar({detail:{avatarUrl:'/temporary/avatar'}});await p.nicknameChanged({detail:{value:'小林'}});
 const profile=JSON.parse(JSON.stringify(p.data.profile));h.m.disk.delete('/temporary/avatar');h.m.failDisk(true);
 await p.nicknameChanged({detail:{value:'无法保存'}});expect(p.data.profile).toEqual(profile);h.m.failDisk(false);
 h.launch();h.app.onShow();await h.app.auth.ready;const next=h.page('settings');next.onLoad();next.onShow();expect(next.data.profile).toEqual(profile);expect(h.m.disk.get(next.data.profile.avatarUrl)).toBe('image-bytes');
});
it('ignores pending nickname reviews and avatar callbacks from a previous session or unloaded page',async()=>{
 const h=harness();h.m.wx.canIUse=()=>true;await h.app.auth.login();const p=h.page('settings');p.onLoad();p.onShow();p.nicknameChanged({detail:{value:'旧回调'}});
 h.app.auth.logout();await h.app.auth.login();h.m.disk.set('/temporary/avatar','old');p.nicknameReviewed({detail:{pass:true}});p.chooseAvatar({detail:{avatarUrl:'/temporary/avatar'}});
 expect(h.app.service.profile.read()).toEqual({nickname:'',avatarUrl:''});
 const next=h.page('settings');next.onLoad();next.onShow();next.nicknameChanged({detail:{value:'已离开'}});next.onUnload();next.nicknameReviewed({detail:{pass:true}});next.chooseAvatar({detail:{avatarUrl:'/temporary/avatar'}});
 expect(h.app.service.profile.read()).toEqual({nickname:'',avatarUrl:''});
});
it('clears feedback text and pending thank-you when the home account changes',async()=>{
 const h=harness();await h.app.auth.login();h.app.service.store.change(s=>s.xiaoda.setup='done');const page=h.page('home');page.onLoad();page.onShow();
 page.setData({feedbackOpen:true,feedbackDraft:{message:'A 的私人反馈'},homeThank:true});h.app.auth.logout();
 expect(page.data).toMatchObject({feedbackOpen:false,feedbackDraft:{},homeThank:false});
});


it('wires payment device diagnostics and the cautious retry modal through the authenticated platform',async()=>{
 const h=harness();let orders=0;
 h.m.wx.getDeviceInfo=()=>({platform:'android',model:'Pixel fixture',system:'Android fixture'});
 h.m.wx.getAppBaseInfo=()=>({version:'8.0.68',SDKVersion:'3.10.2'});
 h.m.wx.getAccountInfoSync=()=>({miniProgram:{version:'1.2.3'}});
 h.m.wx.canIUse=()=>true;h.m.wx.requestVirtualPayment=o=>o.fail({errCode:-5,errMsg:'requestVirtualPayment:fail unknown'});
 h.m.respond(o=>{
  const data=h.m.defaultResponse(o).data;
  if(o.url.endsWith('/catalog'))return {statusCode:200,data:{...data,available:true,paymentDiagnostics:1,plans:[{id:'room_member_year',plan:'year',price:2400,days:365}]}};
  if(o.url.endsWith('/diagnostics'))return {statusCode:200,data:{receipt:o.data.eventId}};
  if(o.url.endsWith('/orders')){const orderId='fixture-'+(++orders);return {statusCode:200,data:{...data,orderId,status:'unpaid',payment:{mode:'short_series_goods',signData:JSON.stringify({offerId:'1450681249',goodsPrice:2400,buyQuantity:1,productId:'room_member_year',currencyType:'CNY',env:0,outTradeNo:orderId}),paySig:'fixture',signature:'fixture'}}};}
  if(o.url.includes('/orders/request/'))return {statusCode:200,data:{...data,status:'unpaid'}};
  return {statusCode:200,data};
 });
 await h.app.auth.login();await expect(h.app.service.billing.purchase()).rejects.toMatchObject({errCode:-5});
 h.m.confirm(false);await expect(h.app.service.billing.purchase()).rejects.toThrow('上一笔支付尚未确认');
 expect(orders).toBe(1);expect(h.app.service.billing.snapshot().pending).toBe(true);
 expect(h.m.calls.find(c=>c.modal)?.modal).toMatchObject({title:'确认上一笔付款状态',confirmText:'重新购买',cancelText:'继续查询'});
 expect(h.m.calls.find(c=>c.data?.stage==='native_fail')?.data).toMatchObject({platform:'android',model:'Pixel fixture',system:'Android fixture',wechatVersion:'8.0.68',sdkVersion:'3.10.2',appVersion:'1.2.3',errCode:-5});
});

it('does not let a late cashier callback overwrite a renewal after logging back in',async()=>{
 vi.useFakeTimers();
 const h=harness(),payments=[];
 h.m.wx.getDeviceInfo=()=>({platform:'ios'});
 h.m.wx.getAppBaseInfo=()=>({version:'8.0.68'});
 h.m.wx.canIUse=()=>true;
 h.m.wx.requestVirtualPayment=o=>payments.push(o);
 h.m.respond(o=>{
  const data=h.m.defaultResponse(o).data;
  if(o.url.endsWith('/catalog'))return {statusCode:200,data:{...data,available:true,iosAvailable:true,paymentDiagnostics:1,plans:[{id:'room_member_week',plan:'week',price:703,days:7}]}};
  if(o.url.endsWith('/diagnostics'))return {statusCode:200,data:{receipt:o.data.eventId}};
  if(o.url.endsWith('/orders')){
   const orderId=o.data.requestId;
   const signData=JSON.stringify({offerId:'1450681249',goodsPrice:703,buyQuantity:1,productId:o.data.productId,currencyType:'CNY',env:0,outTradeNo:orderId});
   return {statusCode:200,data:{...data,orderId,status:'unpaid',payment:{mode:'short_series_goods',signData,paySig:'fixture',signature:'fixture'}}};
  }
  if(o.url.includes('/orders/request/'))return {statusCode:200,data:{...data,status:'paid',credits:{...data.credits,freeRemaining:0,remaining:0,unlimited:true,membership:{plan:'week',expiresAt:Math.floor(Date.now()/1000)+604800}}}};
  return {statusCode:200,data};
 });
 await h.app.auth.login();
 const previous=h.app.service,first=previous.billing.purchase('week');
 await vi.advanceTimersByTimeAsync(9000);
 expect((await first).credits.unlimited).toBe(true);
 h.app.auth.logout();await h.app.auth.login();
 expect(h.app.service).not.toBe(previous);
 const renewal=h.app.service.billing.purchase('week');
 await vi.advanceTimersByTimeAsync(0);
 const file=h.app.service.root+'/purchases.json',saved=h.m.disk.get(file);
 expect(JSON.parse(saved).pending.requestId).toBe(JSON.parse(payments[1].signData).outTradeNo);
 payments[0].fail({errCode:4,errMsg:'requestVirtualPayment:fail'});
 await vi.advanceTimersByTimeAsync(0);
 expect(h.m.disk.get(file)).toBe(saved);
 payments[1].fail({errCode:-2});
 await expect(renewal).rejects.toMatchObject({errCode:-2});
});
