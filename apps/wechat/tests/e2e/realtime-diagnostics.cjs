// Use the shared pool with WECHAT_TEST_DATA_ROOT=xunju-test-rrdiag and
// WECHAT_API_URL='' during build. All inputs and WeChat API failures are synthetic.
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path');
const {WECHAT_PROJECT_PATH:project,WECHAT_WS_ENDPOINT:endpoint,WECHAT_ARTIFACT_DIR:out}=process.env;
if(!project||!endpoint||!out)throw Error('Use the shared WeChat pool');
const automator=require('/Volumes/mac2/codex-builds/wechat-instance-pool/runner/node_modules/miniprogram-automator');
const wait=ms=>new Promise(resolve=>setTimeout(resolve,ms));
async function until(label,check){
  for(let n=0;n<80;n++){const value=await check();if(value)return value;await wait(100);}
  throw Error('Timed out waiting for '+label);
}
(async()=>{
  assert.ok(fs.readFileSync(path.join(project,'app.js'),'utf8').includes('xunju-test-rrdiag'));
  const {emptyState,freshHouse}=await import('../../src/lib/model.js');
  const mini=await automator.connect({wsEndpoint:endpoint}),mocked=[];
  const read=fn=>mini.evaluate('function(){return ('+fn.toString()+')();}');
  const onPage=route=>until(route,async()=>{
    const p=await mini.currentPage();
    return p.path===route&&await p.data('accountReady')&&p;
  });
  const mock=async(name,fn)=>{await mini.mockWxMethod(name,fn);mocked.push(name);};
  const shot=name=>mini.screenshot({path:path.join(out,name+'.png')});
  try{
    assert.match(await read(()=>getApp().service.root),/\/xunju-test-rrdiag\//);
    await until('initial navigation',()=>read(()=>{
      const pages=getCurrentPages();return pages[pages.length-1]?.accountPageReady&&!pages.some(p=>p.welcomeOpening);
    }));
    const state=emptyState(),house=freshHouse('拍照诊断验证');
    house.id='diagnostic-fixture';house.xiaoda.intro='done';state.houses=[house];
    Object.assign(state.xiaoda,{setup:'done',enabled:false,feedback:'done',tutorialStep:0});
    await mini.evaluate(function(state){
      getApp().service.store.change(s=>Object.assign(s,state),true);
      getApp().__captureTest={calls:0,events:[],toasts:0};return true;
    },state);
    await mock('getRealtimeLogManager',function(){
      const append=(tag,data)=>{if(tag==='rrdiag')getApp().__captureTest.events.push(data);};
      return {info:append,error:append,addFilterMsg(){}};
    });
    await mock('chooseMedia',function(options){
      getApp().__captureTest.calls++;
      options.fail({errMsg:'chooseMedia:fail can only be invoked by user TAP gesture',errno:112});
    });
    await mock('showToast',function(options){
      if(options.title==='操作未完成，请重试；已填写内容仍保留')getApp().__captureTest.toasts++;
    });
    await mini.reLaunch('/pages/home/index');
    const rounds=[];
    for(let n=0;n<3;n++){
      const home=await onPage('pages/home/index');
      const card=await until('house card',()=>home.$('.house'));
      const start=Date.now();await card.tap();
      const detail=await onPage('pages/detail/index');
      const row=await until('category',()=>detail.$('.category-head .field-row'));
      rounds.push(Date.now()-start);
      if(n<2){await mini.navigateBack();continue;}
      const front=await row.$('.swipe-shell'),pos=await front.offset();
      const finger=x=>({identifier:1,clientX:x,pageX:x,clientY:pos.top+16,pageY:pos.top+16});
      await front.touchstart({touches:[finger(310)]});
      await front.touchmove({touches:[finger(140)]});
      await front.touchend({touches:[],changeTouches:[finger(140)]});
      await until('exposed tray',()=>row.data('actions'));
      await shot('swipe');
      const buttons=await row.$$('.swipe-action');assert.equal(buttons.length,3);
      await buttons[2].touchstart({touches:[finger(320)]});
      await buttons[2].touchend({touches:[],changeTouches:[finger(320)]});
      await buttons[2].tap();
      await until('first toast',()=>read(()=>getApp().__captureTest.toasts===1));
      await (await detail.$('.camera-button')).tap();
      await until('second toast',()=>read(()=>getApp().__captureTest.toasts===2));
    }
    const result=await read(()=>getApp().__captureTest);
    assert.equal(result.calls,2);
    const events=result.events.filter(e=>e.op==='media.pick');
    assert.deepEqual(events.map(e=>[e.entry,e.phase]),[
      ['swipe','start'],['swipe','fail'],['floating','start'],['floating','fail']
    ]);
    assert.equal(events[0].attempt,events[1].attempt);
    assert.equal(events[2].attempt,events[3].attempt);
    assert.notEqual(events[0].attempt,events[2].attempt);
    for(const e of [events[1],events[3]]){
      assert.equal(e.reason,'gesture');assert.equal(e.via,'callback');assert.equal(e.errno,112);
    }
    assert.ok(!JSON.stringify(result).includes('diagnostic-fixture'));
    const report={roundsMs:rounds,calls:result.calls,toasts:result.toasts,
      traces:events.map(({entry,gesture,phase,reason,via,attempt})=>({entry,gesture,phase,reason,via,attempt}))};
    fs.writeFileSync(path.join(out,'realtime-diagnostics.json'),JSON.stringify(report,null,2));
    console.log(JSON.stringify(report));
  }finally{
    try{for(const name of mocked.reverse())await mini.restoreWxMethod(name);}finally{mini.disconnect();}
  }
})().catch(error=>{console.error(error);process.exitCode=1;});
