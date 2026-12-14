const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const automator=require('/Volumes/mac2/codex-builds/wechat-instance-pool/runner/node_modules/miniprogram-automator');
if(!process.env.WECHAT_WS_ENDPOINT||!process.env.WECHAT_ARTIFACT_DIR)throw Error('Shared pool lease required');
const timeout=setTimeout(()=>{console.error('Property credits component review timed out');process.exit(1);},90000);
(async()=>{
 const mini=await automator.connect({wsEndpoint:process.env.WECHAT_WS_ENDPOINT});
 const output=process.env.WECHAT_ARTIFACT_DIR;
 async function render(data,name){
  console.log('Rendering',name);
  const state=await mini.evaluate(data=>new Promise((resolve,reject)=>{
   const page=getCurrentPages().slice(-1)[0];
   if(page.route!=='pages/review/index')return reject(Error('Isolated review page required'));
   page.setData(data,()=>wx.nextTick(()=>resolve({remaining:page.data.remaining,authenticated:page.data.authenticated})));
  }),data);
  assert.equal(state.remaining,data.remaining);
  await mini.screenshot({path:path.join(output,name+'.png')});
 }
 try{
  await mini.reLaunch('/pages/review/index');
  const page=await mini.currentPage();
  await page.waitFor('#property-credits');
  const component=await page.$('#property-credits');
  const initial={remaining:2,authenticated:true,busy:false,pending:false,error:'',unlimited:false,membership:null};
  await render(initial,'credits-wechat-ready');
  await render({...initial,remaining:0,membership:{plan:'expired'}},'credits-wechat-empty');
  await render({...initial,remaining:0,unlimited:true,membership:{plan:'lifetime',legacy:true}},'credits-wechat-legacy');
  await render({...initial,authenticated:false},'credits-wechat-guest');
  await render({...initial,pending:true},'credits-wechat-pending');
  await render(initial,'credits-wechat-restored');
  const select=async plan=>{
   const button=await component.$('.plan-'+plan);
   await button.tap();
   await page.waitFor(async()=>await page.data('selected')===plan);
   await mini.screenshot({path:path.join(output,'selected-'+plan+'.png')});
  };
  await select('week');
  await select('lifetime');
  await (await component.$('.purchase')).tap();
  await page.waitFor(async()=>await page.data('purchases')===1);
  fs.writeFileSync(path.join(output,'credits-scope.json'),JSON.stringify({component:true,realTaps:['week','lifetime','purchase'],fixtureBalance:[0,2],livePayment:false,productionIntegration:false},null,2));
 }finally{clearTimeout(timeout);mini.disconnect();}
})().catch(error=>{console.error(error);process.exit(1);});
