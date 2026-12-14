// Keep the same call timing and the page's existing success, fail and
// complete callbacks. No navigation parameters are sent to the log service.
export function pageDiagnostics(){
  try{return getApp()?.diagnostics;}catch{return null;}
}
export function navigate(method,options,host=wx,log=pageDiagnostics()){
  if(!log)return options===undefined?host[method]():host[method](options);
  let failed=false;
  const record=error=>{
    if(failed)return;
    failed=true;log.fail('wx.'+method,error,{target:options?.url});
  };
  try{
    return host[method]({...options,fail(error){
      record(error);return options?.fail?.call(this,error);
    }});
  }catch(error){record(error);throw error;}
}
