import {it,expect,vi} from 'vitest';
import {plans,membershipInfo,canCreate} from '../src/lib/membership.js';
import {createBilling} from '../src/lib/billing.js';
import {validateCreditBalance} from '../src/lib/credit-client.js';

const free={version:1,migrated:true,freeRemaining:2,remaining:2};
const member=membership=>({...free,freeRemaining:0,remaining:0,unlimited:true,membership});

it('blocks creation at the exact expiry boundary even without a new response',()=>{
 const clock=vi.spyOn(Date,'now').mockReturnValue(999999);
 try{
  const credits=validateCreditBalance(member({plan:'week',expiresAt:1000}));
  expect(canCreate(membershipInfo(credits))).toBe(true);
  clock.mockReturnValue(1000000);
  expect(membershipInfo(credits)).toEqual({unlimited:false,membership:{plan:'expired'}});
  expect(canCreate(membershipInfo(credits))).toBe(false);
  expect(membershipInfo(member({plan:'lifetime',legacy:false})).unlimited).toBe(true);
 }finally{clock.mockRestore();}
});

it.each([{unlimited:true},member({plan:'week'}),member({plan:'year',expiresAt:0}),member({plan:'expired'}),
 member({plan:'fake'}),{...member({plan:'week',expiresAt:5000}),remaining:2},
 {...member({plan:'expired'}),unlimited:false,remaining:5,paidRemaining:3},
 {...member({plan:'week',expiresAt:5000}),paidRemaining:-1}
])('fails closed for malformed membership data: %j',invalid=>{
 expect(()=>validateCreditBalance({...free,...invalid})).toThrow('会员');
});

const offers=plans.map((item,index)=>({...item,price:[653,2010,4999][index]}));

it('uses each platform price independently and requires confirmation again after a change',async()=>{
 let prices=offers;
 const api=vi.fn(async(method,args)=>{
  expect(args.url.endsWith('/catalog')).toBe(true);
  return {statusCode:200,data:{plans:prices,available:true,creditVersion:1}};
 });
 const billing=createBilling(api,{url:'https://example.test'});
 expect(billing.snapshot().plans.every(item=>item.price==null)).toBe(true);
 expect((await billing.refreshRules()).plans.map(item=>item.displayPrice)).toEqual(['¥6.53','¥20.10','¥49.99']);
 prices=[{...offers[1],price:3100}];
 await expect(billing.purchase('year',2010)).rejects.toThrow('价格已更新');
 expect(billing.snapshot().plans[1].displayPrice).toBe('¥31');
 expect(billing.snapshot().pending).toBe(false);
 api.mockRejectedValueOnce(Error('offline'));
 await expect(billing.refreshRules()).rejects.toThrow('offline');
 expect(billing.snapshot().plans.every(item=>item.price==null)).toBe(true);
 expect(billing.snapshot().available).toBe(false);
});

it.each([[{price:0}],[{price:true}],[{price:2.5}],[{days:7}],[{price:'200'}],[{},{}]])('rejects invalid and duplicate quotes',async(...rows)=>{
 const api=vi.fn(async()=>({statusCode:200,data:{available:true,creditVersion:1,plans:rows.map(row=>({...offers[1],...row}))}}));
 const billing=createBilling(api,{url:'https://example.test'});
 await expect(billing.purchase('year')).rejects.toThrow('已更新');
 expect(billing.snapshot().available).toBe(false);
 expect(api).toHaveBeenCalledTimes(1);
});

it.each([['week',653],['year',2010],['lifetime',4999]])('charges only the selected %s plan and waits for verified access',async(plan,price)=>{
 const productId='room_member_'+plan,orderId='order-001';
 const session={account:'a'.repeat(64),token:'token',packs:0,credits:free};
 const paid=member(plan==='lifetime'?{plan,legacy:false}:{plan,expiresAt:Math.floor(Date.now()/1000)+10000});
 const signed={offerId:'1450681249',productId,goodsPrice:price,currencyType:'CNY',buyQuantity:1,env:0,outTradeNo:orderId};
 let charges=0,orders=0;
 const api=async(method,args)=>{
  if(method==='requestVirtualPayment'){
   charges++;expect(JSON.parse(args.signData)).toEqual(signed);expect(billing.snapshot().credits).toEqual(charges===1?free:paid);return {};
  }
  let data;
  if(args.url.endsWith('/catalog'))data={plans:offers,available:true,creditVersion:1};
  else if(args.url.endsWith('/orders')){
   orders++;expect(args.data.productId).toBe(productId);expect(args.data.price).toBeUndefined();
   data={packs:0,credits:orders===1?free:paid,orderId,status:'unpaid',payment:{mode:'short_series_goods',signData:JSON.stringify(signed),paySig:'signed',signature:'user'}};
  }else data={packs:0,credits:paid,status:'paid'};
  return {statusCode:200,data};
 };
 const billing=createBilling(api,{url:'https://example.test',session});
 await billing.purchase(plan);
 expect(billing.snapshot().credits).toEqual(paid);
 if(plan==='lifetime'){
  for(const sku of plans)await expect(billing.purchase(sku.plan)).rejects.toThrow('买断');
  expect(orders).toBe(1);expect(charges).toBe(1);
 }else{
  await billing.purchase(plan);
  expect(orders).toBe(2);expect(charges).toBe(2);
 }
});

it('keeps only remaining paid credits when a cached week expires',()=>{
 const credits=validateCreditBalance({...member({plan:'week',expiresAt:1}),paidRemaining:6});
 expect(membershipInfo(credits)).toMatchObject({unlimited:false,membership:{plan:'expired'},remaining:6});
 expect(validateCreditBalance({...member({plan:'expired'}),unlimited:false,remaining:6,paidRemaining:6}).remaining).toBe(6);
});

it('never sells the old ten-credit offer or an unknown plan',async()=>{
 const api=vi.fn(async()=>({statusCode:200,data:{available:true,creditVersion:1,product:{id:'room_capacity_10',price:199,size:10}}}));
 const billing=createBilling(api,{url:'https://example.test'});
 await expect(billing.purchase('old')).rejects.toThrow('请选择');
 await expect(billing.purchase('year')).rejects.toThrow('已更新');
 expect(api).toHaveBeenCalledTimes(1);
});

it('recovers a paid week before a delayed WeChat error and keeps late callbacks on the original order',async()=>{
 vi.useFakeTimers();
 try{
  const started=Date.now(),orders=[],reports=[],native=[],checks=[];
  const legacy={...free,freeRemaining:0,paidRemaining:8,remaining:8};
  const confirmed={...member({plan:'week',expiresAt:Math.floor(started/1000)+604800}),paidRemaining:8};
  const api=async(method,args)=>{
   if(method==='requestVirtualPayment')return new Promise((resolve,reject)=>native.push({resolve,reject}));
   if(args.url.endsWith('/diagnostics')){
    reports.push([args.url.split('/').at(-2),args.data.stage]);
    return {statusCode:200,data:{receipt:args.data.eventId}};
   }
   if(args.url.endsWith('/catalog'))return {statusCode:200,data:{plans:offers,available:true,iosAvailable:true,creditVersion:1,paymentDiagnostics:1}};
   const paid=Date.now()-started>=28000;
   const data={packs:1,credits:paid?confirmed:legacy};
   if(args.url.endsWith('/orders')){
    orders.push(args.data.requestId);
    const orderId='order-'+orders.length;
    const signData=JSON.stringify({offerId:'1450681249',currencyType:'CNY',goodsPrice:offers[0].price,buyQuantity:1,env:0,productId:offers[0].id,outTradeNo:orderId});
    return {statusCode:200,data:{...data,orderId,status:'unpaid',payment:{mode:'short_series_goods',signData,paySig:'signed',signature:'user'}}};
   }
   const id=args.url.split('/').at(-1);
   checks.push(id);
   return {statusCode:200,data:{...data,status:paid&&id===orders[0]?'paid':'unpaid'}};
  };
  const billing=createBilling(api,{url:'https://example.test',platform:()=>'ios',session:{account:'a'.repeat(64),token:'token',packs:1,credits:legacy}});
  const first=billing.purchase('week');
  await vi.advanceTimersByTimeAsync(27000);
  expect(billing.snapshot()).toMatchObject({pending:true,busy:true,credits:legacy});
  await expect(billing.purchase('week')).rejects.toThrow('正在处理');
  await vi.advanceTimersByTimeAsync(11000);
  expect(billing.snapshot()).toMatchObject({pending:false,busy:false,credits:confirmed});
  await first;
  expect(orders).toHaveLength(1);expect(native).toHaveLength(1);
  expect(new Set(checks)).toEqual(new Set(orders));
  await vi.advanceTimersByTimeAsync(83036);
  expect(vi.getTimerCount()).toBe(0);
  const renewal=billing.purchase('week');
  await vi.advanceTimersByTimeAsync(0);
  native[0].reject({errCode:4,errMsg:'requestVirtualPayment:fail'});
  await vi.advanceTimersByTimeAsync(0);
  expect(reports).toContainEqual([orders[0],'native_fail']);
  expect(reports).not.toContainEqual([orders[1],'native_fail']);
  expect(billing.snapshot()).toMatchObject({pending:true,busy:true,credits:confirmed});
  native[1].reject({errCode:-2,errMsg:'cancel'});
  await expect(renewal).rejects.toMatchObject({errCode:-2});
  expect(billing.snapshot()).toMatchObject({pending:false,busy:false,credits:confirmed});
  expect(vi.getTimerCount()).toBe(0);
 }finally{vi.useRealTimers();}
});
