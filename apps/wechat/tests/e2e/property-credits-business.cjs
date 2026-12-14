// Shared-pool production page evidence. Identity and catalog are disposable mocks.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const automator=require('/Volumes/mac2/codex-builds/wechat-instance-pool/runner/node_modules/miniprogram-automator');
if(!process.env.WECHAT_WS_ENDPOINT||!process.env.WECHAT_ARTIFACT_DIR)throw Error('Shared pool lease required');
const output=process.env.WECHAT_ARTIFACT_DIR;
const nativeReview=process.env.WECHAT_POOL_UI_REVIEW==='1';
async function step(name,fn){let timer;console.log(name);try{return await Promise.race([fn(),new Promise((_,reject)=>timer=setTimeout(()=>reject(Error('Timed out: '+name)),18000))]);}finally{clearTimeout(timer);}}
async function until(read,predicate,attempts=80){for(let n=0;n<attempts;n++){const value=await read();if(predicate(value))return value;await new Promise(r=>setTimeout(r,100));}throw Error('State wait timed out');}
(async()=>{
 const mini=await step('connect',()=>automator.connect({wsEndpoint:process.env.WECHAT_WS_ENDPOINT}));
 // Keep App.callFunction return values synchronous; poll async state from Node.
 const evaluate=(fn,...args)=>mini.evaluate(fn.toString(),...args);
 const capture=name=>mini.screenshot({path:path.join(output,name+'.png')});
 const pageData=()=>evaluate(function(){const p=getCurrentPages().slice(-1)[0];return p?.route==='pages/capacity/index'?p.data:null;});
 try{
  const guest=await step('spend one free point in isolated storage',()=>evaluate(function(){
   const app=getApp();
   if(!app.service.root.includes('/xunju-test-property-credits-'))throw Error('Isolated data root required');
   const before=app.service.store.capacity().remaining;
   app.service.store.add('测试房源');
   return {id:app.service.root.split('/').pop(),before,after:app.service.store.capacity().remaining};
  }));
  assert.match(guest.id,/^h[a-z0-9]+$/);
  assert.equal(guest.before,2);
  assert.equal(guest.after,1);
  const account={
    account:'a'.repeat(64),token:'t'.repeat(43),packs:0,limit:2,capacity:{version:2,freeLimit:2},
    credits:{version:1,migrated:true,remaining:1,freeRemaining:1},guestClaim:{guestId:guest.id,freeSpent:1},
    creditVersion:1,available:false
  };
  await step('mock account with guest claim receipt',async()=>{
   await mini.mockWxMethod('login',{code:'credits-ui-fixture'});
   await mini.mockWxMethod('request',{statusCode:200,data:account});
  });
  await step('start login',()=>evaluate(function(){getApp().auth.login();return true;}));
  const auth=await step('wait for login',()=>until(()=>evaluate(function(){return getApp().auth.snapshot();}),s=>s.state!=='checking'));
  assert.equal(auth.state,'authenticated',auth.error);
  await step('open production credits',()=>evaluate(function(){
   getApp().service.store.change(state=>{state.xiaoda.setup='done';state.xiaoda.enabled=false;state.xiaoda.feedback='done';});
   wx.reLaunch({url:'/pages/capacity/index'});return true;
  }));
  assert.equal((await step('wait for production page',()=>until(pageData,d=>d?.authenticated&&d.remaining===1))).remaining,1);
  assert.ok(await evaluate(function(){return getApp().service.store.get().houses.some(h=>h.name==='测试房源');}));
  await step('capture page before query',()=>capture('credits-wechat-page-before-query'));
  await step('wait for component',()=>until(()=>evaluate(function(){
   const p=getCurrentPages().slice(-1)[0],component=p.selectComponent('#property-credits');
   if(!component)return false;
   component.createSelectorQuery().select('.purchase').boundingClientRect(rect=>{getApp().__creditsRendered=!!rect?.width;}).exec();
   return !!getApp().__creditsRendered;
  }),Boolean));
  await step('capture production credits',()=>capture('credits-wechat-production'));
  assert.equal((await pageData()).plans.every(offer=>offer.price===null),true);
  assert.equal(await evaluate(function(){
   return getCurrentPages().slice(-1)[0].selectComponent('#property-credits').data.quoted;
  }),false);
  // On base library 3.17.3 Page.$ may hang. The foreground path waits for
  // an actual operator tap and observes the resulting catalog change.
  let restore;
  if(!nativeReview){
   const page=await step('read page for real taps',()=>mini.currentPage());
   const component=await step('find component',()=>page.$('#property-credits'));
   const buy=await step('find purchase button',()=>component.$('.purchase'));
   assert.equal(await step('read unavailable label',()=>buy.text()),'此方案暂不可用');
   assert.ok(await step('guard unavailable purchase',()=>buy.attribute('disabled')));
   restore=await step('find refresh',()=>component.$('.restore'));
  }
  await step('capture unavailable purchase',()=>capture('credits-wechat-unavailable'));
  const quote={id:'room_member_year',plan:'year',days:365,price:2101};
  await mini.mockWxMethod('request',{statusCode:200,data:{...account,available:true,iosAvailable:true,plans:[quote]}});
  if(nativeReview)console.log('ACTION: tap 刷新会员状态 on the simulator');
  else await step('tap refresh credits',()=>restore.tap());
  const refreshed=await until(pageData,d=>d&&!d.busy&&!d.error&&d.plans.some(p=>p.id===quote.id&&p.price===quote.price),nativeReview?4800:80);
  assert.equal(refreshed.remaining,1);
  assert.equal(await evaluate(function(){return getApp().service.store.capacity().remaining;}),1);
  await new Promise(resolve=>setTimeout(resolve,450));
  await step('capture restored balance',()=>capture('credits-wechat-restored'));
  await step('open settings',()=>evaluate(function(){wx.switchTab({url:'/pages/settings/index'});return true;}));
  await step('verify settings balance',()=>until(()=>evaluate(function(){
   const p=getCurrentPages().slice(-1)[0];return p?.route==='pages/settings/index'&&p.data.remaining===1;
  }),Boolean));
  await new Promise(resolve=>setTimeout(resolve,450));
  await step('capture settings',()=>capture('credits-wechat-settings'));
  fs.writeFileSync(path.join(output,'credits-business-scope.json'),JSON.stringify({productionPage:true,rendered:true,realTaps:['refresh'],identity:'mock',payment:'not invoked',guestSpent:1,remaining:1,nativeReview,refreshedPrice:quote.price},null,2));
 }finally{mini.disconnect();}
})().catch(error=>{console.error(error);process.exitCode=1;});
