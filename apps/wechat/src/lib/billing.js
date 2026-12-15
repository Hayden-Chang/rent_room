import {paymentDiagnostic,paymentFailed,paymentCancelled} from './payment-diagnostics.js';
import {HOUSE_PACK} from './capacity.js';
import {plans,pricedPlans,membershipInfo} from './membership.js';
import {CREDIT_VERSION,DEFAULT_FREE_LIMIT,policyFreeLimit,validateEntitlement} from './capacity-policy.js';
import {validateCreditBalance} from './credit-client.js';

export function createBilling(api,{url='',session=null,onExpired=()=>{},read=()=>null,write=()=>{},readPolicy=()=>null,writePolicy=()=>{},onChange=()=>{},supported=()=>true,platform=()=>'unknown',device=()=>({}),confirmRetry=async()=>false,wait=ms=>new Promise(r=>setTimeout(r,ms))}={}) {
  let cached={packs:0,pending:null},freeLimit=DEFAULT_FREE_LIMIT,refreshTask=null,rulesTask=null,busy=false,available=false,credits=session?.credits?validateCreditBalance(session.credits):null;
  try{const saved=JSON.parse(readPolicy()||'null');if(saved?.url===url)freeLimit=policyFreeLimit(saved.capacity);}catch{}
  try{const saved=JSON.parse(read()||'null');if(saved?.url===url&&saved.account===session?.account&&Number.isSafeInteger(saved.packs)&&saved.packs>=0)cached=saved;}catch{}
  if(session)cached={...cached,account:session.account,packs:session.packs};
  if(session?.capacity!==undefined)acceptPolicy(session.capacity);
  let diagnosticsEnabled=false,diagnosticsTask=null;
  cached.paymentEvents=Array.isArray(cached.paymentEvents)?cached.paymentEvents.slice(-10):[];
  function flushDiagnostics(){
    if(!diagnosticsEnabled||!session?.token||diagnosticsTask)return diagnosticsTask;
    diagnosticsTask=(async()=>{
      while(cached.paymentEvents.length){
        const item=cached.paymentEvents[0];
        const response=await api('request',{url:url+'/orders/request/'+encodeURIComponent(item.requestId)+'/diagnostics',method:'POST',timeout:3000,
          header:{'content-type':'application/json',Authorization:'Bearer '+session.token},data:item.event});
        if(response.statusCode!==200||response.data?.receipt!==item.event.eventId)return;
        cached.paymentEvents=cached.paymentEvents.filter(e=>e.event.eventId!==item.event.eventId);persist();
      }
    })().catch(()=>{}).finally(()=>{diagnosticsTask=null;});
    return diagnosticsTask;
  }
  function report(stage,error={},durationMs=0,requestId=cached.pending?.requestId){
    if(!diagnosticsEnabled||!requestId)return;
    try{
      const event={...paymentDiagnostic(stage,error,{...device(),platform:platform()},durationMs),eventId:'pd'+Date.now().toString(36)+Math.random().toString(36).slice(2,14)};
      cached.paymentEvents.push({requestId,event});cached.paymentEvents=cached.paymentEvents.slice(-10);persist();
      void flushDiagnostics();
    }catch{} // Diagnostics must never prevent checkout or overwrite its result.
  }
  let offers=pricedPlans();
  const snapshot=()=>({packs:cached.packs,freeLimit,configured:!!url,available,plans:offers,busy,account:cached.account||'',pending:!!cached.pending,credits});
  function persist(){write(JSON.stringify({...cached,url}));}
  function acceptPolicy(policy){
    if(policy===undefined)return;
    const next=policyFreeLimit(policy);
    if(!Number.isSafeInteger(next+cached.packs*HOUSE_PACK.size))throw Error('房源额度信息无效，请稍后重试');
    const changed=next!==freeLimit;freeLimit=next;
    // Policy is public and API-scoped; never cache identity or packs here.
    try{writePolicy(JSON.stringify({url,capacity:{version:2,freeLimit}}));}catch{}
    if(changed)onChange();
  }
  let requestTask=Promise.resolve();
  function request(...args){
    const work=requestTask.catch(()=>{}).then(()=>send(...args));requestTask=work;return work;
  }
  async function send(path,method='GET',data,authenticated=true) {
    if(!url)throw Error('会员暂未开放购买，请稍后再试');
    if(authenticated&&!session?.token)throw Error('请重新登录微信后重试');
    const token=authenticated?session.token:'';
    const response=await api('request',{url:url+path,method,data,timeout:12000,header:{'content-type':'application/json','x-rent-room-capacity-version':CREDIT_VERSION,...(token?{Authorization:'Bearer '+token}:{})}});
    if(response.statusCode===401){onExpired();throw Error('登录已过期，请重新登录');}
    if(response.statusCode<200||response.statusCode>=300){const error=Error(response.data?.detail?.message||'购买记录暂时无法确认，请稍后重试');error.code=response.data?.detail?.code;throw error;}
    // Apply the balance before releasing the request queue. Older refresh/order
    // replies cannot overwrite a later reserve or commit response.
    if(authenticated&&session?.credits){credits=validateCreditBalance(response.data?.credits);onChange();}
    return response.data;
  }
  function accept(data){
    const next=validateEntitlement(data);
    if(!Number.isSafeInteger((next.freeLimit??freeLimit)+next.packs*HOUSE_PACK.size))throw Error('房源额度信息无效，请稍后重试');
    cached.packs=next.packs;persist();acceptPolicy(data.capacity);onChange();return snapshot();
  }
  function catalog(){
    if(rulesTask)return rulesTask;
    rulesTask=(async()=>{
      const result=await request('/catalog','GET',undefined,false);
      acceptPolicy(result.capacity);
      diagnosticsEnabled=result.paymentDiagnostics===1;void flushDiagnostics();
      const enabled=result.creditVersion===1&&result.available===true&&(platform()!=='ios'||result.iosAvailable===true);
      offers=pricedPlans(enabled?result:null);
      available=offers.some(item=>item.price!==null);
      return result;
    })().catch(error=>{offers=pricedPlans();available=false;throw error;}).finally(()=>{rulesTask=null;});return rulesTask;
  }
  async function refreshRules(){if(!url||busy||refreshTask)return snapshot();await catalog();return snapshot();}
  async function orderState(){
    if(!cached.pending)return null;
    const order=await request('/orders/request/'+encodeURIComponent(cached.pending.requestId));
    if(!['paid','pending','unpaid','closed','refunded','missing'].includes(order.status))throw Error('订单状态暂时无法确认，请稍后重试');
    accept(order);
    if(['paid','closed','refunded','missing'].includes(order.status)||order.status==='unpaid'&&cached.pending?.retryable===true){cached.pending=null;persist();}
    return order;
  }
  async function refresh(){
    if(!url)return snapshot();
    if(busy)return snapshot();
    if(refreshTask)return refreshTask;
    refreshTask=(async()=>{
      await catalog();
      if(session){accept(await request('/entitlements'));await orderState();}return snapshot();})().finally(()=>{refreshTask=null;});
    return refreshTask;
  }
  async function waitForPayment(p){
    const requestId=cached.pending.requestId,started=Date.now();
    report('native_start');
    const native=(async()=>{
      let failure;
      try{await api('requestVirtualPayment',{mode:p.mode,signData:p.signData,paySig:p.paySig,signature:p.signature});}catch(error){failure=error;}
      // The cashier can finish after this order is paid and a renewal has started.
      report(failure?'native_fail':'native_success',failure||{},Date.now()-started,requestId);
      return {failure};
    })();
    // WeChat can keep the cashier open long after the server confirms delivery.
    // Serialize checks so a late unpaid reply cannot overwrite a confirmed order.
    for(const delay of [8000,10000,12000,15000,20000,25000,30000]){
      let timer;
      const callback=await Promise.race([native,new Promise(resolve=>{timer=setTimeout(resolve,delay);})]);
      clearTimeout(timer);
      if(callback)return callback;
      const result=await orderState().catch(()=>null);
      if(result?.status==='paid')return {paid:true};
      if(result?.status==='refunded')throw Error('该订单已退款，会员未开通');
      if(!cached.pending)throw Error('订单无法确认，请刷新会员状态');
    }
    throw Error('支付结果正在确认，请点击刷新会员状态，避免重复付款');
  }
  async function purchase(plan='year',shownPrice=offers.find(item=>item.plan===plan)?.price??undefined){
    if(busy)throw Error('正在处理购买，请稍候');
    if(!plans.some(item=>item.plan===plan))throw Error('请选择有效的会员方案');
    busy=true;
    try{
      // Finish an older background refresh before checkout; its response must
      // not overwrite newly confirmed capacity with a stale pre-payment count.
      if(refreshTask)await refreshTask;
      if(rulesTask)await rulesTask;
      if(!supported())throw Error('当前微信版本暂不支持购买，请更新微信后重试');
      const product=await catalog();
      if(product.creditVersion!==1)throw Error('会员服务暂未就绪，请稍后再试');
      if(!product.available)throw Error('会员暂未开放购买，请稍后再试');
      if(platform()==='ios'&&!product.iosAvailable)throw Error('当前暂不支持在 iPhone 上购买，请稍后再试');
      const selected=offers.find(item=>item.plan===plan);
      if(!selected?.price)throw Error('会员方案已更新，请刷新后重试');
      if(shownPrice!==undefined&&selected.price!==shownPrice)throw Error('价格已更新，请确认后重新购买');
      const old=await orderState();
      if(old?.status==='paid')return snapshot();
      if(cached.pending&&old&&['pending','unpaid'].includes(old.status)){
        const unresolved=()=>Error('上一笔支付尚未确认，请刷新会员状态；已扣款或等待苹果确认时请勿重新购买');
        if(old.status!=='unpaid'||!await confirmRetry())throw unresolved();
        // Recheck after the user reviews their bill; a delayed payment wins over retry.
        const latest=await orderState();
        if(latest?.status==='paid')return snapshot();
        if(cached.pending){
          if(latest?.status!=='unpaid')throw unresolved();
          report('retry_confirmed');cached.pending=null;persist();
        }
      }
      if(membershipInfo(credits).membership?.plan==='lifetime')throw Error('已永久买断，请勿重复购买');
      cached.pending={requestId:'cp'+Date.now().toString(36)+Math.random().toString(36).slice(2,14)};persist();
      let order;
      try{
        order=await request('/orders','POST',{requestId:cached.pending.requestId,productId:selected.id,platform:platform()});
      }catch(error){
        if(error?.code==='RENT_ROOM_UNAVAILABLE'){
          cached.pending=null;persist();
          await catalog().catch(()=>{});
        }
        throw error;
      }
      if(order.capacity!==undefined)accept(order);
      if(order.status==='paid'){accept(order);cached.pending=null;persist();return snapshot();}
      const p=order.payment;
      if(!p||p.mode!=='short_series_goods'||typeof p.signData!=='string'||!p.paySig||!p.signature)throw Error('支付信息无效，请稍后重试');
      let signed;
      try{signed=JSON.parse(p.signData);}catch{throw Error('支付信息无效，请稍后重试');}
      if(signed?.offerId!==HOUSE_PACK.offerId||signed.goodsPrice!==selected.price||signed.buyQuantity!==1||signed.productId!==selected.id||signed.currencyType!=='CNY'||signed.env!==0||signed.outTradeNo!==order.orderId){
        cached.pending=null;persist();
        await catalog().catch(()=>{});
        throw Error('支付金额或商品不一致，已取消本次购买，请确认新价格');
      }
      const {paid,failure}=await waitForPayment(p);
      if(paid)return snapshot();
      if(failure&&paymentCancelled(failure)){cached.pending=null;persist();throw failure;}
      if(failure&&paymentFailed(failure)){cached.pending.retryable=true;persist();}
      // A client success (or timeout) never grants capacity. Reconcile on server.
      for(let n=0;n<(failure?1:4);n++){
        const result=await orderState();
        if(result?.status==='paid')return snapshot();
        if(result?.status==='refunded')throw Error('该订单已退款，会员未开通');
        if(n<3&&!failure)await wait(600);
      }
      if(failure)throw failure;
      throw Error('支付结果正在确认，请点击刷新会员状态，避免重复付款');
    }finally{busy=false;}
  }
  let creditTask=Promise.resolve();
  function creditRequest(path,data){
    const work=creditTask.catch(()=>{}).then(async()=>{try{const result=await request(path,'POST',data);validateCreditBalance(result.credits);return result;}catch(error){throw error instanceof Error?error:Error('请联网确认房源点数后重试，已有记录已保留');}});
    creditTask=work;return work;
  }
  async function migrateCredits(active){
    if(credits?.migrated)return credits;
    return (await creditRequest('/credits/migrate',{active})).credits;
  }
  async function creditOperation(requestId,action){
    const result=await creditRequest('/credits/operations',{requestId,action});
    if(result.operation?.requestId!==requestId||!['reserved','committed','cancelled'].includes(result.operation.state))throw Error('新建结果尚未确认，请重试');
    return result;
  }
  async function inheritGuestCredits(guestId,freeSpent){
    return (await creditRequest('/credits/guest-claims',{guestId,freeSpent})).guestClaim;
  }
  return {snapshot,refresh,refreshRules,purchase,migrateCredits,creditOperation,inheritGuestCredits};
}
