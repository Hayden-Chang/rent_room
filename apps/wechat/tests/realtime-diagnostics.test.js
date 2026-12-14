import {describe,it,expect,vi} from 'vitest';
import fs from 'node:fs';
import vm from 'node:vm';
import {navigate} from '../src/lib/navigation.js';
import {createBilling} from '../src/lib/billing.js';
import {createPlaces} from '../src/lib/places.js';
import {createFeedback} from '../src/lib/feedback.js';
import {startSpeedTest} from '../src/lib/speed-test.js';
import {createPlatform} from '../src/lib/platform.js';
import {mockWx} from './helpers/wx.js';
import {accountWx} from './helpers/account-fixture.js';

function record(m=mockWx()){
  const logs=[];
  const write=level=>(tag,event)=>logs.push({level,tag,...event});
  const manager={info:write('info'),error:write('error'),warn:write('warn'),addFilterMsg:vi.fn()};
  Object.assign(m.wx,{
    getRealtimeLogManager:()=>manager,
    getDeviceInfo:()=>({model:'Redmi K40 Pro',platform:'android',system:'Android 13',deviceId:'private-device'}),
    getAppBaseInfo:()=>({version:'8.0.60',SDKVersion:'3.17.3'}),
    getAccountInfoSync:()=>({miniProgram:{version:'1.2.3',envVersion:'release',appId:'private-app'}}),
    getAppAuthorizeSetting:()=>({cameraAuthorized:'denied',microphoneAuthorized:'authorized',locationAuthorized:'private'})
  });
  return {...m,logs,manager};
}
function fixture(){
  const m=record(),service=createPlatform(m.wx),id=service.store.add('private-house');
  return {...m,service,id};
}
const flush=()=>new Promise(resolve=>setImmediate(resolve));
function appFixture(){
  const m=record(accountWx());let app;
  vm.runInNewContext(fs.readFileSync('dist/app.js','utf8'),{
    wx:m.wx,App:a=>app=a,getApp:()=>app,getCurrentPages:()=>[{route:'pages/detail/index?house=private'}],setTimeout,clearTimeout,console
  });
  app.onLaunch();return {...m,app};
}

describe('WeChat realtime diagnostics',()=>{
  it('retains native picker errors with entry, build and permission context before the generic toast',async()=>{
    const {service,id,logs,callbacks,manager}=fixture();
    const failure={errMsg:'chooseMedia:fail api scope is not declared in the privacy agreement',errno:112,errCode:-1,detail:'private-value'};
    callbacks.chooseMedia=o=>o.fail(failure);
    const picked=service.chooseMedia(id,'private-field','touchend');
    await expect(picked).rejects.toBe(failure);
    expect(logs[0]).toMatchObject({op:'media.pick',phase:'start'});
    expect(logs).toHaveLength(2);
    expect(logs[1]).toMatchObject({tag:'rrdiag',op:'media.pick',phase:'fail',level:'error',entry:'swipe',gesture:'touchend',
      attempt:logs[0].attempt,durationMs:expect.any(Number),errMsg:failure.errMsg,errno:112,errCode:-1,
      model:'Redmi K40 Pro',platform:'android',system:'Android 13',wechatVersion:'8.0.60',sdkVersion:'3.17.3',appVersion:'1.2.3',
      cameraAuthorized:'denied',microphoneAuthorized:'authorized',node:'field',via:'callback',pickerAvailable:true});
    expect(manager.addFilterMsg).toHaveBeenCalledWith('rrdiag');
    expect(JSON.stringify(logs)).not.toContain('private');
    expect(service.store.house(id).media).toHaveLength(0);
  });
  it('distinguishes cancellation, copy failure, issue staging and persisted attachment',async()=>{
    const {service,id,logs,callbacks,disk}=fixture();
    callbacks.chooseMedia=o=>o.fail({errMsg:'chooseMedia:fail cancel'});
    await expect(service.chooseMedia(id)).rejects.toHaveProperty('errMsg');
    expect(logs.at(-1)).toMatchObject({phase:'cancel',level:'info',entry:'floating'});
    callbacks.chooseMedia=o=>o.success({tempFiles:[{tempFilePath:'/private-photo',size:1}]});
    await expect(service.stageIssueMedia(id)).rejects.toThrow('missing');
    expect(logs.at(-1)).toMatchObject({op:'media.copy',entry:'issue',phase:'fail'});
    disk.set('/private-photo',new Uint8Array([3]).buffer);
    const staged=await service.stageIssueMedia(id);
    expect(logs.at(-1)).toMatchObject({op:'media.stage',phase:'success',entry:'issue'});
    service.discardIssueMedia(staged);
    await service.chooseMedia(id);
    expect(logs.at(-1)).toMatchObject({op:'media.attach',entry:'floating',phase:'success'});
    expect(new Set(logs.filter(e=>e.phase==='start').map(e=>e.attempt)).size).toBe(4);
    expect(JSON.stringify(logs)).not.toContain('private');
  });
  it('logs write failure without claiming saved media, limits repeats and records recovery',async()=>{
    const {service,id,logs,io,callbacks,disk,wx:serviceWx}=fixture();
    disk.set('/private-photo',new Uint8Array([1]).buffer);
    callbacks.chooseMedia=o=>o.success({tempFiles:[{tempFilePath:'/private-photo',size:1}]});
    const write=io.writeFileSync;
    io.writeFileSync=(path,value)=>{if(path.endsWith('state.pending.json'))throw Error('disk full');write(path,value);};
    await service.chooseMedia(id);
    for(let i=0;i<10;i++)service.store.answer(id,'f1_1','value','private-address');
    expect(logs.filter(e=>e.op==='store.save'&&e.phase==='fail')).toHaveLength(1);
    expect(logs.some(e=>e.op==='media.attach'&&e.phase==='success')).toBe(false);
    expect(logs.some(e=>e.op==='media.attach'&&e.phase==='fail')).toBe(true);
    expect(service.store.house(id).media).toHaveLength(1);
    io.writeFileSync=write;expect(service.store.save()).toBe(true);
    expect(logs.at(-1)).toMatchObject({op:'store.save',phase:'recovered'});
    const reloaded=createPlatform(serviceWx).store.house(id);
    expect(reloaded.answers.f1_1.value).toBe('private-address');
    expect(reloaded.media).toHaveLength(1);
    expect(disk.has(reloaded.media[0].path)).toBe(true);
    expect(JSON.stringify(logs)).not.toContain('private');
  });
  it('isolates missing, throwing and partially supported logging from success and failure',async()=>{
    const {service,id,callbacks,wx,disk}=fixture();
    const error={errMsg:'chooseMedia:fail system busy'};
    callbacks.chooseMedia=o=>o.fail(error);
    for(const get of [undefined,()=>{throw Error('unsupported');},()=>({error(){throw Error('overflow');},info(){throw Error('overflow');}})]){
      wx.getRealtimeLogManager=get;await expect(service.chooseMedia(id)).rejects.toBe(error);
    }
    wx.getDeviceInfo=()=>{throw Error('device unavailable');};
    callbacks.chooseMedia=o=>o.success({tempFiles:[{tempFilePath:'/tmp/test',size:1}]});
    disk.set('/tmp/test',new Uint8Array([1]).buffer);
    await service.chooseMedia(id);
    expect(service.store.house(id).media).toHaveLength(1);
  });
  it('reports HTTP, synchronous and callback failures without serializing URLs, secrets or native payloads',async()=>{
    const {wx,service,logs}=fixture();
    wx.request=o=>o.success({statusCode:503,data:{detail:{message:'private-body'}}});
    await service.api('request',{url:'https://private-server/orders/request/private-id?token=private',data:{key:'private'}});
    expect(logs.at(-1)).toMatchObject({op:'http.orderStatus',statusCode:503});
    const failure={errMsg:'getLocation:fail timeout https://private.site/path?tk=secret Bearer privateKey 22.54321,114.1234 /user/name.jpg 深圳市南山 private',errno:12};
    wx.getLocation=o=>o.fail(failure);
    await expect(service.api('getLocation')).rejects.toBe(failure);
    wx.previewMedia=()=>{throw Error('private filename');};
    await expect(service.preview([{path:'private'}])).rejects.toThrow('private');
    expect(logs.map(e=>e.op)).toEqual(['http.orderStatus','wx.getLocation','wx.previewMedia']);
    expect(logs[1].errMsg).toContain('timeout');
    expect(JSON.stringify(logs)).not.toMatch(/private|secret|22\.54321|114\.1234|深圳|name\.jpg|Bearer/);
  });
  it('routes a swipe, the third button touchend and a delayed tap through the built page exactly once',async()=>{
    const {app,wx,logs}=appFixture();
    const id=app.service.store.get().houses[0]?.id||app.service.store.add('private-house');
    let page,spec,pending;
    const ctx={wx,getApp:()=>app,Page:p=>page=p,Component:c=>spec=c,setTimeout,clearTimeout,console};
    vm.runInNewContext(fs.readFileSync('dist/pages/detail/index.js','utf8'),ctx);
    vm.runInNewContext(fs.readFileSync('dist/components/field-row/index.js','utf8'),ctx);
    const setData=function(patch){Object.assign(this.data,patch);};
    Object.assign(page,{setData,accountId:app.auth.scope,inputFilling(){}});
    page.data.id=id;
    const row={...spec.methods,data:{...spec.data,field:{id:'f1_1'}},setData,
      triggerEvent(name,detail){if(name==='action')pending=page.action({detail});}};
    wx.showToast=vi.fn();
    const order=[],manager=wx.getRealtimeLogManager();
    wx.getRealtimeLogManager=()=>{order.push('log');return manager;};
    wx.chooseMedia=vi.fn(o=>{
      order.push('choose');
      o.fail({errMsg:'chooseMedia:fail can only be invoked by user TAP gesture',errno:'112'});
      o.fail({errMsg:'chooseMedia:fail duplicate'});
    });
    const finger=x=>[{clientX:x,clientY:20}];
    row.start({touches:finger(280),timeStamp:0});
    row.end({changedTouches:finger(120),timeStamp:100});
    expect(row.data.actions).toBe(true);
    const currentTarget={dataset:{action:'media',tray:true}};
    row.start({currentTarget,touches:finger(271),timeStamp:300});
    row.end({currentTarget,changedTouches:finger(271),timeStamp:350});
    row.action({currentTarget,type:'tap'});
    await pending;
    expect(wx.chooseMedia).toHaveBeenCalledTimes(1);
    expect(order[0]).toBe('choose');
    expect(wx.showToast).toHaveBeenCalledTimes(1);
    expect(wx.showToast.mock.calls[0][0].title).toBe('操作未完成，请重试；已填写内容仍保留');
    expect(logs.filter(e=>e.phase==='fail')).toHaveLength(1);
    expect(logs.at(-1)).toMatchObject({op:'media.pick',entry:'swipe',gesture:'touchend',errno:112,reason:'gesture',page:'detail'});
    wx.chooseMedia=o=>o.fail({errMsg:'chooseMedia:fail cancel'});
    page.capture();await flush();
    expect(logs.at(-1)).toMatchObject({entry:'floating',gesture:'tap',phase:'cancel'});
    expect(wx.showToast).toHaveBeenCalledTimes(1);
  });
  it('records only known routes on navigation failure and preserves the original callback',async()=>{
    const {app,wx,logs}=appFixture();
    let page;
    vm.runInNewContext(fs.readFileSync('dist/pages/home/index.js','utf8'),{wx,getApp:()=>app,Page:p=>page=p,setTimeout,clearTimeout,console});
    page.accountId=app.auth.scope;
    wx.navigateTo=o=>o.fail?.({errMsg:'navigateTo:fail page stack overflow /pages/detail/index?id=private-house'});
    page.open({currentTarget:{dataset:{id:'private-house'}}});
    expect(logs.at(-1)).toMatchObject({op:'wx.navigateTo',phase:'fail',target:'detail'});
    await expect(app.service.api('navigateTo',{url:'/pages/private-page/index?token=private'})).rejects.toHaveProperty('errMsg');
    expect(logs.at(-1)).not.toHaveProperty('target');
    const fail=vi.fn(),complete=vi.fn(),failure={errMsg:'redirectTo:fail timeout'};
    wx.redirectTo=o=>{o.fail(failure);o.complete(failure);};
    navigate('redirectTo',{url:'/pages/issue/index?id=private',fail,complete},wx,app.diagnostics);
    expect(fail).toHaveBeenCalledWith(failure);expect(complete).toHaveBeenCalledWith(failure);
    expect(logs.at(-1)).toMatchObject({target:'issue',reason:'timeout'});
    expect(JSON.stringify(logs)).not.toContain('private');
  });
  it('separates session rejection and login recovery without leaking code or token',async()=>{
    const {app,logs,respond,defaultResponse}=appFixture();
    respond(()=>({statusCode:403,data:{token:'private-token'}}));
    expect(await app.auth.login()).toBe(false);
    expect(logs.at(-1)).toMatchObject({op:'auth.session',statusCode:403});
    respond(defaultResponse);
    expect(await app.auth.login()).toBe(true);
    expect(logs.at(-1)).toMatchObject({op:'auth.login',phase:'success'});
    expect(JSON.stringify(logs)).not.toMatch(/private|test-one-time-code|token-|aaaaaaa/);
  });
  it('distinguishes a native payment result from server-confirmed credit, and filters user cancellation',async()=>{
    const {service,wx,logs}=fixture();
    wx.requestVirtualPayment=o=>o.fail({errCode:-2,errMsg:'requestVirtualPayment:fail'});
    await expect(service.api('requestVirtualPayment',{paySig:'private'})).rejects.toHaveProperty('errCode',-2);
    expect(logs.at(-1)).toMatchObject({op:'wx.requestVirtualPayment',phase:'cancel',level:'info'});
    wx.requestVirtualPayment=o=>o.success({receipt:'private'});
    await service.api('requestVirtualPayment',{signature:'private'});
    expect(logs.at(-1)).toMatchObject({op:'wx.requestVirtualPayment',phase:'success'});
    expect(logs.some(e=>e.phase==='paid')).toBe(false);
    const url='https://private';
    const billing=createBilling(service.api,{url,log:service.log,session:{token:'private',account:'private',packs:0},
      read:()=>JSON.stringify({url,account:'private',packs:0,pending:{requestId:'private'}})});
    wx.request=o=>o.success({statusCode:200,data:o.url.endsWith('/catalog')?{}:o.url.endsWith('/entitlements')?{packs:0}:{status:'paid',packs:1}});
    expect((await billing.refresh()).packs).toBe(1);
    expect(logs.filter(e=>e.phase==='paid')).toHaveLength(1);
    expect(logs.at(-1)).toMatchObject({op:'payment.reconcile',phase:'paid'});
    expect(JSON.stringify(logs)).not.toContain('private');
  });
  it('preserves failures hidden by feedback, map and speed test translations and ignores an intentional abort',async()=>{
    const {service,logs,wx}=fixture();
    wx.request=o=>o.success({statusCode:200,data:{status:{infocode:'1003'},receipt:'private-receipt'}});
    await expect(createPlaces(service.api,'private-key',service.log).search('private-address')).rejects.toThrow();
    expect(logs.at(-1)).toMatchObject({op:'map.search',providerCode:1003});
    await expect(createFeedback(service.api,'https://private',service.log).submit({requestId:'private-id',content:'private-note'})).rejects.toThrow();
    expect(logs.at(-1)).toMatchObject({op:'feedback.receipt'});
    wx.request=o=>{o.fail({errMsg:'request:fail url not in domain list https://private',errno:6});return {onHeadersReceived(){}};};
    await expect(startSpeedTest(wx,undefined,undefined,service.log).promise).rejects.toThrow();
    expect(logs.at(-1)).toMatchObject({op:'speed.test',stage:'network',errno:6,reason:'domain'});
    wx.request=o=>({onHeadersReceived(){},abort(){o.fail({errMsg:'request:fail abort'});}});
    const task=startSpeedTest(wx,undefined,undefined,service.log);task.cancel();
    await expect(task.promise).rejects.toThrow('取消');
    expect(logs).toHaveLength(3);
    expect(JSON.stringify(logs)).not.toContain('private');
  });
  it('logs invalid ZIP data without recording the name, path, contents or user selection',async()=>{
    const {service,callbacks,disk,logs}=fixture();
    disk.set('/private-file',new Uint8Array([1,2,3]).buffer);
    callbacks.chooseMessageFile=o=>o.success({tempFiles:[{name:'private-file.zip',path:'/private-file'}]});
    await expect(service.selectImport()).rejects.toThrow();
    expect(logs.at(-1)).toMatchObject({op:'zip.scan',phase:'fail'});
    expect(JSON.stringify(logs)).not.toContain('private');
  });
  it('separates synchronous exceptions from native failure callbacks without exposing identifiers',async()=>{
    const {wx,service,id,logs}=fixture();
    delete wx.chooseMedia;
    await expect(service.chooseMedia(id,'node:category:private-name','tap')).rejects.toThrow();
    expect(logs.at(-1)).toMatchObject({op:'media.pick',via:'throw',reason:'unavailable',pickerAvailable:false,node:'category'});
    wx.chooseMedia=o=>o.fail({errMsg:'chooseMedia:fail system permission denied',errno:104});
    await expect(service.chooseMedia(id,'node:group:private-id','tap')).rejects.toHaveProperty('errno',104);
    expect(logs.at(-1)).toMatchObject({op:'media.pick',via:'callback',node:'group',reason:'permission',pickerAvailable:true});
    expect(JSON.stringify(logs)).not.toContain('private');
  });
  it('fills only missing generic errors and limits repeated logging without hiding a distinct native code',()=>{
    const {logs,service:{log}}=fixture();
    const failure={errMsg:'previewMedia:fail system busy',errCode:5};
    log.fail('wx.previewMedia',failure);
    log.fallback(failure);
    log.fallback({...failure,errCode:6});log.fallback({...failure,errCode:6});
    log.fallback({...failure,errCode:7});
    log.fallback(Error('private validation message'));
    log.fallback({errMsg:'chooseMessageFile:fail cancel'});
    expect(logs.map(e=>[e.op,e.errCode])).toEqual([['wx.previewMedia',5],['ui.native',6],['ui.native',7]]);
  });
  it('never treats an empty successful callback as an attached photo and keeps repeated taps distinct',async()=>{
    const {logs,callbacks,service,id}=fixture();
    callbacks.chooseMedia=o=>o.success({tempFiles:[]});
    await service.chooseMedia(id);
    expect(logs.map(e=>e.phase)).toEqual(['start','empty']);
    callbacks.chooseMedia=o=>o.fail({errMsg:'chooseMedia:fail system busy'});
    for(let i=0;i<2;i++)await expect(service.chooseMedia(id)).rejects.toHaveProperty('errMsg');
    expect(logs.filter(e=>e.phase==='fail').map(e=>e.attempt)).toEqual([2,3]);
    expect(service.store.house(id).media).toHaveLength(0);
  });
  it('separates scope-specific permissions, and redacts credentials and provider payloads',async()=>{
    const {service,logs,wx}=fixture();
    wx.getAppAuthorizeSetting=()=>({cameraAuthorized:'denied',locationAuthorized:'authorized'});
    wx.getLocation=o=>o.fail({errMsg:'getLocation:fail auth deny token=busy private-key'});
    await expect(service.api('getLocation')).rejects.toHaveProperty('errMsg');
    expect(logs.at(-1)).toMatchObject({op:'wx.getLocation',locationAuthorized:'authorized',reason:'permission'});
    expect(logs.at(-1)).not.toHaveProperty('cameraAuthorized');
    wx.request=o=>o.fail({errMsg:'request:fail network disconnected',errorCode:-100});
    for(const action of ['reserve','commit','cancel']){
      await expect(service.api('request',{url:'https://private/credits/operations',data:{action,requestId:'private'}})).rejects.toHaveProperty('errorCode');
      expect(logs.at(-1)).toMatchObject({op:'credits.'+action,errorCode:-100});
    }
    expect(JSON.stringify(logs)).not.toMatch(/busy|private|token/);
  });
  it('reports damaged records and avatar copies without serializing raw file data',()=>{
    const {service,logs,wx,disk}=fixture();
    expect(()=>service.profile.saveAvatar('/private-avatar')).toThrow();
    expect(logs.at(-1)).toMatchObject({op:'profile.avatar',reason:'missing'});
    disk.set(service.root+'/state.json','private-broken-file');
    const reopened=createPlatform(wx);
    expect(reopened.store.status().blocked).toBe(true);
    expect(logs.at(-1)).toMatchObject({op:'store.load',phase:'fail'});
    expect(disk.get(service.root+'/state.json')).toBe('private-broken-file');
    expect(JSON.stringify(logs)).not.toContain('private');
  });
  it('reports failed login and uncaught errors without logging JS messages, stack contents or credentials',async()=>{
    const {app,wx,logs}=appFixture();
    wx.login=o=>o.fail({errMsg:'login:fail timeout',errno:17,code:'private-login'});
    expect(await app.auth.login()).toBe(false);
    expect(logs.some(e=>e.op==='auth.login'&&e.errno===17)).toBe(true);
    app.onError('TypeError: private-note at pages/detail/index.js:1:234');
    app.onUnhandledRejection({reason:Error('private data'),promise:{}});
    expect(logs.slice(-2).map(e=>e.op)).toEqual(['app.error','app.rejection']);
    expect(logs.at(-2)).toMatchObject({type:'TypeError',frame:'pages/detail/index.js:1:234'});
    app.onError('ReferenceError: private at pages/private/index.js:1:42');
    expect(logs.at(-1)).not.toHaveProperty('frame');
    expect(JSON.stringify(logs)).not.toContain('private');
    expect(app.service.store.status().blocked).toBe(false);
  });
});
