import {diagnostics,apiOperation} from './realtime-diagnostics.js';
import {createFeedback} from './feedback.js';
import {createPlaces} from './places.js';
import {createCommute} from './commute.js';
import {createStore} from './store.js';
import {uid,clone} from './model.js';
import {writeBackup,readBackup,checkTransfer,CHUNK_BYTES} from './files.js';
import {writeIssue} from './issues.js';
import {createBilling} from './billing.js';
import {dataRoot,validAccountId} from './account-storage.js';
import {createCreditClient} from './credit-client.js';
import {inheritGuestCredits,rememberGuestAllowance} from './guest-credit-claims.js';
import {createAccountProfile} from './account-profile.js';

export function createPlatform(wx,{root=dataRoot(wx),session=null,onExpired=()=>{},migrationActive=0,firstVisit=false}={}) {
  const log=diagnostics(wx);
  const fs=wx.getFileSystemManager(),current=root+'/state.json',previous=root+'/previous.json';
  try{fs.mkdirSync(root,true);}catch{}
  try{fs.mkdirSync(root+'/media',true);}catch{}
  const exists=p=>{try{fs.accessSync(p);return true;}catch{return false;}};
  const creditsPath=root+'/property-credits.json';
  const adapter={readCredits:()=>exists(creditsPath)?fs.readFileSync(creditsPath,'utf8'):null,
    writeCredits(text){const tmp=creditsPath+'.pending';fs.writeFileSync(tmp,text,'utf8');fs.renameSync(tmp,creditsPath);},
    read:()=>exists(current)?fs.readFileSync(current,'utf8'):null,previous:()=>exists(previous)?fs.readFileSync(previous,'utf8'):null,
    prepareExamples(houses){for(const house of houses){const media=house.media[0],path=root+'/'+media.path;fs.writeFileSync(path,fs.readFileSync('assets/examples/'+house.id+'.jpg'));media.path=path;}},
    write(text,{keepPrevious=false}={}){const tmp=root+'/state.pending.json';fs.writeFileSync(tmp,text,'utf8');if(exists(current)&&!keepPrevious)fs.copyFileSync(current,previous);fs.renameSync(tmp,current);},
    preserveCorrupt(){if(exists(current))fs.copyFileSync(current,root+'/preserved-'+Date.now()+'.json');}
  };
  let active=true,epoch=0;
  const api=(name,args={},mediaContext)=>new Promise((resolve,reject)=>{
    const version=epoch,op=apiOperation(name,args),ctx=mediaContext||{start:Date.now()};
    if(name==='navigateTo'||name==='reLaunch')ctx.target=args.url;
    let settled=false;
    const fail=(error,via)=>{
      if(settled)return;
      settled=true;ctx.via=via;
      if(!mediaContext)log.fail(op,error,ctx);
      reject(error);
    };
    const success=value=>{
      if(settled)return;
      if(!active||version!==epoch){fail(Error('登录状态已变化，请重新操作'),'session');return;}
      settled=true;
      if(name==='request'&&!(value?.statusCode>=200&&value.statusCode<300))log.fail(op,null,{...ctx,statusCode:value?.statusCode});
      if(name==='requestVirtualPayment')log.info(op,'success',ctx);
      resolve(value);
    };
    if(!active){fail(Error('请先登录'),'session');return;}
    try{wx[name]({...args,success,fail:error=>fail(error,'callback')});}catch(error){fail(error,'throw');}
  });
  const policyRoot=dataRoot(wx),policyPath=policyRoot+'/capacity-policy.json';let rawStore;
  const billing=createBilling(api,{log,url:typeof __WECHAT_API_URL__==='undefined'?'':__WECHAT_API_URL__,session,onExpired,onChange:()=>{if(rawStore&&validAccountId(session?.account))rememberGuestAllowance(wx,billing.snapshot().credits);rawStore?.refreshCapacity();},
    readPolicy:()=>exists(policyPath)?fs.readFileSync(policyPath,'utf8'):null,
    writePolicy:text=>{try{fs.mkdirSync(policyRoot,true);}catch{}const tmp=policyPath+'.pending';fs.writeFileSync(tmp,text,'utf8');fs.renameSync(tmp,policyPath);},
    read:()=>exists(root+'/purchases.json')?fs.readFileSync(root+'/purchases.json','utf8'):null,
    write:text=>{const tmp=root+'/purchases.pending.json';fs.writeFileSync(tmp,text,'utf8');fs.renameSync(tmp,root+'/purchases.json');},
    platform:()=>{const p=wx.getDeviceInfo?.().platform;return p==='ios'?'ios':p==='android'?'android':'unknown';},
    device:()=>{const d=wx.getDeviceInfo?.()||{},a=wx.getAppBaseInfo?.()||{};return {model:d.model,system:d.system,wechatVersion:a.version,sdkVersion:a.SDKVersion,appVersion:wx.getAccountInfoSync?.().miniProgram?.version};},
    confirmRetry:async()=>{
      const result=await api('showModal',{title:'确认上一笔付款状态',content:'上一笔订单尚未确认付款。若已扣款，或正在等待苹果确认，请选择继续查询。仅在确认未扣款、且没有待处理付款时重新购买。',confirmText:'重新购买',cancelText:'继续查询'});
      return result.confirm===true;
    },
    supported:()=>{
      if(typeof wx.requestVirtualPayment!=='function'||wx.canIUse&&!wx.canIUse('requestVirtualPayment'))return false;
      if(wx.getDeviceInfo?.().platform==='ios'){
        const v=(wx.getAppBaseInfo?.().version||'0').split('.').map(Number);
        return v[0]>8||v[0]===8&&(v[1]>0||v[1]===0&&(v[2]||0)>=68);
      }
      return true;
    }
  });
  const remoteCredits=validAccountId(session?.account);let creditReserved=null;
  if(remoteCredits)rememberGuestAllowance(wx,billing.snapshot().credits);
  const ensureActive=()=>{if(!active)throw Error('登录状态已变化，请重新操作');};
  rawStore=createStore(adapter,{log,getPacks:()=>billing.snapshot().packs,getFreeLimit:()=>billing.snapshot().freeLimit,firstVisit:firstVisit&&!exists(previous),
    spendCreation:remoteCredits?()=>{if(!creditReserved)throw Error('请联网确认房源点数后新建');}:null,
    onHouseCreated:remoteCredits?s=>{s._creditCreation=creditReserved;}:()=>{}});const store={};
  for(const [name,fn] of Object.entries(rawStore))store[name]=(...args)=>{if(!active)throw Error('请先登录');return fn(...args);};
  const creditClient=remoteCredits?createCreditClient({fs,root,billing,ensureActive,migrationActive,log,
    createLocal(name,id,requestId){ensureActive();creditReserved=requestId;try{return rawStore.add(name,h=>{h.id=id;});}finally{creditReserved=null;}}}):null;
  if(remoteCredits){
    store.capacity=()=>{ensureActive();const info=rawStore.capacity(),balance=billing.snapshot().credits;return {...info,remaining:balance?.migrated?balance.remaining:0};};
    store.checkCapacity=(additional=1)=>{const info=store.capacity();if(additional>info.remaining){const error=Error('房源点数不足，请先购买房源点数');error.code='HOUSE_CAPACITY';throw error;}return info;};
  }
  const profile={};
  for(const [name,fn] of Object.entries(createAccountProfile(fs,root,log)))profile[name]=(...args)=>{if(!active)throw Error('请先登录');return fn(...args);};
  function accountJob(job) {
    const version=epoch;
    return {get cancelled(){if(!active||version!==epoch)throw Error('登录状态已变化，请重新操作');return !!job.cancelled;},onProgress:bytes=>job.onProgress?.(bytes)};
  }
  const MAX_BYTES=50*1024*1024; // Existing per-file capture limit.
  const unlink=path=>{try{fs.unlinkSync(path);}catch{}};
  const exports=new Set(),sharing=new Set(),discarded=new Set();
  const append=(path,chunk)=>{if(chunk.length)fs.appendFileSync(path,chunk.buffer.slice(chunk.byteOffset,chunk.byteOffset+chunk.byteLength));};
  async function* chunks(path) {
    const size=fs.statSync(path).size,fd=fs.openSync({filePath:path,flag:'r'});
    try{for(let position=0;position<size;) {
      const buffer=new ArrayBuffer(Math.min(CHUNK_BYTES,size-position));
      const {bytesRead}=fs.readSync({fd,arrayBuffer:buffer,offset:0,length:buffer.byteLength,position});
      if(!bytesRead)throw Error('文件读取未完成，请重新选择');
      position+=bytesRead;yield new Uint8Array(buffer,0,bytesRead);
    }}finally{fs.closeSync({fd});}
  }
  function transferError(error) {
    const text=error.message||error.errMsg||'';
    if(/full|quota|space|exceed.*storage/i.test(text))return Error('存储空间不足，本次操作未完成，原房源已保留');
    if(/invalid zip|invalid (?:length|distance|block)|unexpected eof/i.test(text))return Error('ZIP 文件损坏或不完整，请重新导出');
    if(/no such file|not exist|ENOENT/i.test(text))return Error('文件已不可用，请重新选择；原房源已保留');
    return error instanceof Error?error:Error(text||'文件操作失败，请重试');
  }
  async function chooseMedia(houseId,fieldId='',gesture='tap') {
    const ctx=log.media(fieldId?'swipe':'floating',gesture,fieldId);
    const saved=await stageIssueMedia(houseId,fieldId,ctx);
    try{
      store.edit(houseId,h=>h.media.push(...saved));
      const {error}=store.status();
      if(error)log.fail('media.attach',Error(error),ctx);
      else if(saved.length)log.info('media.attach','success',ctx);
    }catch(error){log.fail('media.attach',error,ctx);discardIssueMedia(saved);throw error;}
  }
  async function stageIssueMedia(houseId,fieldId='',ctx=log.media('issue','tap',fieldId)) {
    try{
      const house=store.house(houseId);
      if(!house||house.archived)throw Error(house?'归档房源只读':'房源不存在');
    }catch(error){log.fail('media.precheck',error,ctx);throw error;}
    // Keep the native call in the original gesture, before any diagnostic API.
    const pending=api('chooseMedia',{count:9,mediaType:['image','video'],sourceType:['album','camera'],maxDuration:60,sizeType:['compressed']},ctx);
    log.info('media.pick','start',ctx);
    let res;
    try{res=await pending;log.info('media.pick',res?.tempFiles?.length?'success':'empty',ctx);}
    catch(error){log.fail('media.pick',error,ctx);throw error;}
    const saved=[];
    try{
      for(const item of res.tempFiles){if(item.size>MAX_BYTES)throw Error('单个影像不能超过 50 MB');const id=uid(),type=item.fileType==='video'?'video':'image',path=root+'/media/'+id+(type==='video'?'.mp4':'.jpg');fs.copyFileSync(item.tempFilePath,path);saved.push({id,type,path,fieldId,size:item.size||0,duration:item.duration||0,createdAt:new Date().toISOString()});}
      if(saved.length&&ctx.entry==='issue')log.info('media.stage','success',ctx);
      return saved;
    }catch(e){log.fail('media.copy',e,ctx);for(const m of saved)if(!store.house(houseId)?.media.some(x=>x.id===m.id))try{fs.unlinkSync(m.path);}catch{}throw e;}
  }
  function discardIssueMedia(media) {
    for(const item of media)if(item.path.startsWith(root+'/media/')&&!store.get().houses.some(h=>h.media.some(m=>m.path===item.path)))try{fs.unlinkSync(item.path);}catch{}
  }
  function saveIssue(houseId,id,draft,isNew) {
    try{
      for(const item of draft.media)if(!exists(item.path))throw Error('影像文件已不可用，请移除后重新选择');
      store.edit(houseId,h=>writeIssue(h,id,draft,isNew),true);
      if(draft.media.length)log.info('issue.save','success');
    }catch(error){log.fail('issue.save',error);throw error;}
  }
  async function exportFile(ids,job={}) {
    job=accountJob(job);
    if(store.status().blocked)throw Error('当前记录读取失败，请先恢复后再导出');
    if(!Array.isArray(ids)||!ids.length||new Set(ids).size!==ids.length)throw Error('请选择要导出的房源');
    const houses=ids.map(id=>store.house(id));if(houses.some(h=>!h))throw Error('房源已变化，请重新选择');
    const snapshot=clone(houses),path=root+'/transfer-'+uid()+'.zip',name='看房房源-'+ids.length+'套-'+Date.now()+'.zip';
    try {
      checkTransfer(job);fs.writeFileSync(path,new ArrayBuffer(0));
      await writeBackup(snapshot,chunks,chunk=>append(path,chunk),job);checkTransfer(job);
      exports.add(path);log.info('zip.export','success');return {filePath:path,fileName:name};
    }catch(error){log.fail('zip.export',error);unlink(path);throw transferError(error);}
  }
  function discardExport(file) {
    const path=file?.filePath;if(!exports.has(path))return;
    if(sharing.has(path)){discarded.add(path);return;}
    exports.delete(path);discarded.delete(path);unlink(path);
  }
  function shareExport(file) {
    const path=file?.filePath;
    if(!exports.has(path)||!exists(path)){
      discardExport(file);const error=Error('ZIP 已不可用，请重新导出');error.fileUnavailable=true;log.fail('zip.share',error);return Promise.reject(error);
    }
    if(sharing.has(path))return Promise.reject(Error('正在发送 ZIP'));
    if(typeof wx.shareFileMessage!=='function'){
      const error=Error('当前微信不支持文件发送，请更新微信后重试');
      log.fail('zip.share',error);return Promise.reject(error);
    }
    sharing.add(path);
    // No await here: retries from a tap retain that tap's invocation context.
    // The prepared file belongs to the selection until the page discards it.
    return api('shareFileMessage',{filePath:path,fileName:file.fileName}).then(()=>{
      log.info('zip.share','success');return {shared:true};
    },error=>{
      if(/cancel/i.test(error?.errMsg||error?.message||''))return {shared:false};
      const reason=error?.errMsg||error?.message||'';
      const failure=Error(/gesture|user\s*tap/i.test(reason)?'请点击“重试发送”打开微信分享':'发送 ZIP 失败，请重试');failure.cause=error;throw failure;
    }).finally(()=>{sharing.delete(path);if(discarded.has(path))discardExport(file);});
  }
  async function selectImport(job={}){
    job=accountJob(job);
    const res=await api('chooseMessageFile',{count:1,type:'file',extension:['zip']}),file=res.tempFiles[0];
    if(!file||!/\.zip$/i.test(file.name))throw Error('请选择本应用导出的 ZIP 文件');
    const read=()=>chunks(file.path);
    try{
      const backup=await readBackup(read,job);
      log.info('zip.scan','success');return {...backup,read,fileName:file.name};
    }catch(error){log.fail('zip.scan',error);throw transferError(error);}
  }
  async function commitImport(pending,selections,job={}) {
    job=accountJob(job);
    if(!pending||!Array.isArray(selections)||!selections.length||new Set(selections.map(s=>s.id)).size!==selections.length)throw Error('请选择要导入的房源');
    const houses=[],replaceIds=[],oldMedia=[],created=[],sinks=new Map();
    try {
      checkTransfer(job);
      // Once the next transaction rotates previous.json, older recovery media
      // may be reclaimed, but only after checking both surviving snapshots.
      try{oldMedia.push(...JSON.parse(fs.readFileSync(previous,'utf8')).houses.flatMap(h=>h.media||[]));}catch{}
      for(const selection of selections) {
        const source=pending.houses.find(h=>h.id===selection.id),existing=store.house(selection.id);
        if(!source)throw Error('房源选择无效');
        if(!['add','copy','replace'].includes(selection.mode)||existing&&selection.mode==='add'||!existing&&selection.mode==='replace')throw Error('请选择覆盖或新增副本');
        const h=clone(source);
        if(selection.mode==='copy'){h.id=uid();h.name+='（副本）';}
        if(selection.mode==='replace'){replaceIds.push(h.id);oldMedia.push(...existing.media);}
        houses.push(h);
      }
      for(const h of houses)for(const m of h.media||[]) {
          const archive=m.path;m.id=uid();m.path=root+'/media/'+m.id+(m.type==='video'?'.mp4':'.jpg');
          created.push(m.path);fs.writeFileSync(m.path,new ArrayBuffer(0));sinks.set(archive,chunk=>append(m.path,chunk));
      }
      const checked=await readBackup(pending.read,job,sinks);
      if(JSON.stringify(checked.houses)!==JSON.stringify(pending.houses))throw Error('ZIP 已变化，请重新选择');
      checkTransfer(job);store.import(houses,replaceIds);
    }catch(error){log.fail('zip.import',error);for(const path of created)unlink(path);throw transferError(error);}
    // The previous-save recovery snapshot still owns its old media files.
    let previousHouses=[];try{previousHouses=JSON.parse(fs.readFileSync(previous,'utf8')).houses;}catch{}
    const retained=new Set([...store.get().houses,...previousHouses].flatMap(h=>(h.media||[]).map(m=>m.path)));
    for(const m of oldMedia)if(m.path.startsWith(root+'/media/')&&!retained.has(m.path))unlink(m.path);
    log.info('zip.import','success');
    return {added:houses.length-replaceIds.length,replaced:replaceIds.length};
  }
  function removeHouse(id) {
    try{return deleteArchived(id);}catch(error){log.fail('house.delete',error);throw error;}
  }
  function deleteArchived(id) {
    const h=store.house(id);if(!h?.archived)throw Error('请先归档房源');
    const media=clone(h.media||[]);store.remove(id);
    if(store.status().error)throw Error('删除尚未保存，影像文件已保留，请重试保存');
    // Explicit deletion also removes the automatic recovery copy. User exports remain intact.
    if(exists(previous)){const snapshot=JSON.parse(fs.readFileSync(previous,'utf8'));snapshot.houses=snapshot.houses.filter(h=>h.id!==id);fs.writeFileSync(previous,JSON.stringify(snapshot),'utf8');}
    for(const m of media)if(m.path.startsWith(root+'/media/')&&exists(m.path))fs.unlinkSync(m.path);
  }
  return {store,profile,billing,api,log,prepareCredits:async()=>{await creditClient?.initialize();if(remoteCredits)await inheritGuestCredits(wx,root,session.account,billing);},createHouse:name=>creditClient?creditClient.create(name):store.add(name),feedback:createFeedback(api,typeof __WECHAT_API_URL__==='undefined'?'':__WECHAT_API_URL__,log),setActive(value){if(active!==value)epoch++;active=value;if(!active)for(const path of exports)discardExport({filePath:path});},places:createPlaces(api,typeof __TIANDITU_KEY__==='undefined'?'':__TIANDITU_KEY__,log),commute:createCommute(api,typeof __TIANDITU_KEY__==='undefined'?'':__TIANDITU_KEY__,log),chooseMedia,stageIssueMedia,discardIssueMedia,saveIssue,exportFile,shareExport,discardExport,selectImport,commitImport,removeHouse,root,
    preview(media,current){return api('previewMedia',{sources:media.map(m=>({url:m.path,type:m.type})),current:Math.max(0,media.findIndex(m=>m.id===current))});}
  };
}
