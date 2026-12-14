// Only operation labels defined by the app go to WeChat. Never spread options,
// responses or Error objects: they can include a full URL, user input or a token.
const instances=new WeakMap();
const nativeNames=new Set('chooseMedia previewMedia chooseMessageFile shareFileMessage request requestVirtualPayment login getLocation getNetworkType openSetting showModal showActionSheet navigateTo navigateBack redirectTo switchTab reLaunch disableAlertBeforeUnload enableAlertBeforeUnload copyFileSync openSync readFileSync writeFileSync renameSync unlinkSync mkdirSync statSync'.split(' '));
const endpoints={
  'v2/search':'search',geocoder:'geocoder',transit:'transit',drive:'drive',feedback:'feedback',
  catalog:'catalog',entitlements:'entitlements',orders:'orderCreate','credits/migrate':'creditMigrate',
  'credits/operations':'creditOp','credits/guest-claims':'guestClaims'
};
export function apiOperation(name,args){
  if(name!=='request')return nativeNames.has(name)?'wx.'+name:'wx.other';
  const path=typeof args?.url==='string'?args.url.split(/[?#]/,1)[0]:'';
  if(/\/orders\/request\/[^/]+\/diagnostics$/.test(path))return 'http.paymentDiagnostics';
  if(/\/orders\/request\/[^/]+$/.test(path))return 'http.orderStatus';
  const route=Object.keys(endpoints).find(k=>path.endsWith('/'+k));
  if(route==='credits/operations'&&['reserve','commit','cancel'].includes(args.data?.action))return 'credits.'+args.data.action;
  return 'http.'+(endpoints[route]||'other');
}

// Preserve common native reasons verbatim, never arbitrary message tails.
// In particular a short address or token must not depend on a length heuristic.
const words=new Set([
  'fail failed failure ok auth authorize authorized deny denied cancel cancelled canceled permission',
  'permissions system access privacy agreement is not declared in the api scope user tap touch gesture',
  'can only be invoked by must from context require required call calling interface frequency limit',
  'exceed exceeded too many calls frequently busy native internal unknown error invalid param parameter',
  'type data format supported support unsupported available unavailable version timeout timed out',
  'network connect connection refused reset offline request abort aborted interrupted domain list dns',
  'ssl certificate camera album photo image video media audio microphone recorder record device open',
  'use using occupied file directory space storage quota full no such does exist found missing size max',
  'maximum larger than operation background foreground app page stack overflow locked disabled enabled',
  'already pending running ongoing on going choose select read write copy save download service please',
  'retry try again sdk client need launch illegal argument null undefined enospc enoent eacces consent',
  'invoking allow allowed banned currently reached scene setting invoke trigger event touchend mode',
  'depth exists before after previous prohibited revoked limited restricted'
].join(' ').split(' '));
function safeReason(value){
  if(typeof value!=='string')return '';
  const match=/^([a-zA-Z]+):\s*/.exec(value);
  const name=match&&nativeNames.has(match[1])?match[1]+':':'';
  const body=value.slice(name?match[0].length:0,384)
    .replace(/\b(?:bearer|token|openid|authorization|signature|session_key|paySig)\s*[:=]?\s*\S+/gi,' ')
    .replace(/(?:[a-z]+:\/\/|\/|\\)\S+/gi,' ');
  const parts=body.split(/[\s:,;]+/).filter(Boolean).map(word=>words.has(word.toLowerCase())?word:'…');
  return (name+parts.join(' ').replace(/…(?: …)+/g,'…')).slice(0,200);
}
const int=v=>Number.isSafeInteger(v)&&Math.abs(v)<=2147483647;
export function publicError(error){
  const out={};
  try{
    for(const k of ['errno','errCode','errorCode']){
      const raw=error?.[k];
      const code=typeof raw==='string'&&/^-?\d{1,10}$/.test(raw)?Number(raw):raw;
      if(int(code))out[k]=code;
    }
    const msg=safeReason(error?.errMsg);
    if(msg)out.errMsg=msg;
  }catch{}
  return out;
}
function classify(error){
  const text=typeof error==='string'?error:error?.errMsg||error?.message||'';
  if(typeof text!=='string')return 'unknown';
  if(/privacy|隐私/i.test(text))return 'privacy';
  if(/deny|denied|permission|authorize|权限/i.test(text))return 'permission';
  if(/gesture|user tap/i.test(text))return 'gesture';
  if(/unsupported|not support|不支持/i.test(text))return 'unsupported';
  if(/too frequently|frequency limit|频繁/i.test(text))return 'frequency';
  if(/not a function|未开放|未开通|未就绪/i.test(text))return 'unavailable';
  if(/stack overflow|page limit/i.test(text))return 'pageLimit';
  if(/busy|occupied|占用/i.test(text))return 'busy';
  if(/time.?out|timed out|超时/i.test(text))return 'timeout';
  if(/full|quota|\bspace\b|enospc|存储空间/i.test(text))return 'storage';
  if(/not exist|missing|enoent|no such|不存在|不可用.*文件/i.test(text))return 'missing';
  if(/domain list|合法域名/i.test(text))return 'domain';
  if(/network|网络|联网/i.test(text))return 'network';
  if(/50 MB|大小|过大/.test(text))return 'size';
  if(/只读/.test(text))return 'readOnly';
  if(/房源不存在|检查节点不存在/.test(text))return 'missing';
  if(/登录已|登录状态|请先登录/.test(text))return 'session';
  if(/保存失败|未保存|未生效/.test(text))return 'save';
  if(/zip|损坏|解析失败|无效/i.test(text))return 'invalid';
  return 'unknown';
}
function optional(read){try{return read()||{};}catch{return {};}}
// Never include a query string, a custom path or page options.
const pages=new Set('home detail compare settings workplace archive templates import speed-test issue capacity commute welcome new-house template-edit'.split(' '));
const components=new Set('address-picker field-row property-credits template-editor touch-menu wheel-dialog xiaoda'.split(' '));
function pageName(path){
  const name=typeof path==='string'&&/^\/?pages\/([a-z-]+)\/index(?:[?#]|$)/.exec(path)?.[1];
  return pages.has(name)?name:undefined;
}
function environment(wx,failedOp){
  const d=optional(()=>wx.getDeviceInfo()),b=optional(()=>wx.getAppBaseInfo());
  const app=optional(()=>wx.getAccountInfoSync().miniProgram);
  const out={};
  for(const [k,v] of Object.entries({model:d.model,system:d.system,platform:d.platform,wechatVersion:b.version,
    sdkVersion:b.SDKVersion,appVersion:app.version,envVersion:app.envVersion})){
    if(typeof v==='string'&&/^[\w .,+()\-一-龥]{1,64}$/.test(v))out[k]=v;
  }
  if(failedOp==='media.pick'||failedOp==='wx.getLocation'){
    const a=optional(()=>wx.getAppAuthorizeSetting());
    const media=failedOp==='media.pick';
    if(media)out.pickerAvailable=typeof wx.chooseMedia==='function';
    const fields=media?['cameraAuthorized','microphoneAuthorized','albumAuthorized']:['locationAuthorized'];
    for(const k of fields){
      if(['authorized','denied','not determined'].includes(a[k]))out[k]=a[k];
    }
  }
  return out;
}

export function diagnostics(wx){
  if(instances.has(wx))return instances.get(wx);
  const recent=new Map(),reported=new WeakSet();
  let sequence=0,filtered=false;
  function write(op,phase,error,ctx={}){
    try{
      const manager=wx.getRealtimeLogManager?.();
      if(!manager)return;
      const now=Date.now(),failed=phase==='fail';
      const event={op,phase};
      const stack=optional(()=>typeof getCurrentPages==='function'?getCurrentPages():[]);
      const page=pageName(stack[stack.length-1]?.route),target=pageName(ctx.target);
      if(page)event.page=page;
      if(target)event.target=target;
      if(['swipe','floating','issue'].includes(ctx.entry))event.entry=ctx.entry;
      if(['touchend','tap'].includes(ctx.gesture))event.gesture=ctx.gesture;
      if(['field','group','category'].includes(ctx.node))event.node=ctx.node;
      if(failed&&['throw','callback','session'].includes(ctx.via))event.via=ctx.via;
      if(int(ctx.attempt))event.attempt=ctx.attempt;
      if(int(ctx.statusCode))event.statusCode=ctx.statusCode;
      if(int(ctx.providerCode))event.providerCode=ctx.providerCode;
      if(['network','timeout','response','sample','unsupported'].includes(ctx.stage))event.stage=ctx.stage;
      if(Number.isFinite(ctx.start))event.durationMs=Math.min(86400000,Math.max(0,now-ctx.start));
      if(failed){
        Object.assign(event,publicError(error),{reason:classify(error)});
        if(op.startsWith('app.')){
          const raw=typeof error==='string'?error:error?.stack||error?.name||'';
          const type=/\b(TypeError|ReferenceError|SyntaxError|RangeError|URIError|Error)\b/.exec(raw);
          const location=/\b(?:app|pages\/([a-z-]+)\/index|components\/([a-z-]+)\/index)\.js:\d{1,7}:\d{1,7}\b/.exec(raw);
          if(type)event.type=type[1];
          if(location&&(!location[1]||pages.has(location[1]))&&(!location[2]||components.has(location[2])))event.frame=location[0];
        }
        // A failed autosave can recur on every keystroke. Each explicit
        // media attempt, however, must retain its own terminal event.
        if(!event.attempt){
          const key=[op,page,target,event.reason,event.errno,event.errCode,event.errorCode,event.statusCode,event.providerCode,event.errMsg,event.type,event.frame].join('|');
          const last=recent.get(key);
          if(last!==undefined&&now>=last&&now-last<3000)return;
          if(recent.size>=64)recent.delete(recent.keys().next().value);
          recent.set(key,now);
        }
      }
      if(!filtered){optional(()=>manager.addFilterMsg?.('rrdiag'));filtered=true;}
      if(failed||phase==='start')Object.assign(event,environment(wx,failed?op:null));
      manager[failed?'error':'info']?.('rrdiag',event);
    }catch{} // Native telemetry must never change a business result.
  }
  const log={
    media(entry,gesture,fieldId){
      const node=typeof fieldId!=='string'||!fieldId?undefined:fieldId.startsWith('node:category:')?'category':fieldId.startsWith('node:group:')?'group':'field';
      return {entry,gesture,node,start:Date.now(),attempt:++sequence};
    },
    info(op,phase,ctx){write(op,phase,null,ctx);},
    // notify() may replace a native error with a generic toast. Only fill
    // gaps here, since a lower layer usually has the more specific operation.
    fallback(error){
      try{
        if(!error||reported.has(error))return;
        if(error.errMsg)log.fail('ui.native',error);
        else if(error.name&&error.name!=='Error')log.fail('app.caught',error);
      }catch{}
    },
    fail(op,error,ctx){
      try{
        if(error&&typeof error==='object')reported.add(error);
        if(/\bcancel(?:led|ed)?\b/i.test(error?.errMsg||'')||error?.message==='已取消操作'||error?.code==='cancelled'||(op==='wx.requestVirtualPayment'&&(error?.errCode===-2||/cancel/i.test(error?.message||'')))){
          if(ctx?.attempt||op==='wx.requestVirtualPayment')write(op,'cancel',null,ctx);
          return;
        }
        write(op,'fail',error,ctx);
      }catch{}
    }
  };
  instances.set(wx,log);
  return log;
}
