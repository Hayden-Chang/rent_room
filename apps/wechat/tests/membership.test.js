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
  expect(membershipInfo(member({plan:'lifetime',legacy:true})).unlimited).toBe(true);
 }finally{clock.mockRestore();}
});

it.each([{unlimited:true},member({plan:'week'}),member({plan:'year',expiresAt:0}),member({plan:'expired'}),
 member({plan:'fake'}),{...member({plan:'week',expiresAt:5000}),remaining:2}
])('fails closed for malformed membership data: %j',invalid=>{
 expect(()=>validateCreditBalance({...free,...invalid})).toThrow('会员');
});

it.each([['week',600],['year',2400],['lifetime',4800]])('charges only the selected %s plan and waits for verified access',async(plan,price)=>{
 const productId='room_member_'+plan,orderId='order-001';
 const session={account:'a'.repeat(64),token:'token',packs:0,credits:free};
 const paid=member(plan==='lifetime'?{plan,legacy:false}:{plan,expiresAt:Math.floor(Date.now()/1000)+10000});
 const signed={offerId:'1450681249',productId,goodsPrice:price,currencyType:'CNY',buyQuantity:1,env:0,outTradeNo:orderId};
 let charges=0,orders=0;
 const api=async(method,args)=>{
  if(method==='requestVirtualPayment'){
   charges++;expect(JSON.parse(args.signData)).toEqual(signed);expect(billing.snapshot().credits).toEqual(free);return {};
  }
  let data;
  if(args.url.endsWith('/catalog'))data={plans,available:true,creditVersion:1};
  else if(args.url.endsWith('/orders')){
   orders++;expect(args.data.productId).toBe(productId);expect(args.data.price).toBeUndefined();
   data={packs:0,credits:free,orderId,status:'unpaid',payment:{mode:'short_series_goods',signData:JSON.stringify(signed),paySig:'signed',signature:'user'}};
  }else data={packs:0,credits:paid,status:'paid'};
  return {statusCode:200,data};
 };
 const billing=createBilling(api,{url:'https://example.test',session});
 await billing.purchase(plan);
 expect(billing.snapshot().credits).toEqual(paid);
 await expect(billing.purchase(plan)).rejects.toThrow('已开通');
 expect(orders).toBe(1);expect(charges).toBe(1);
});

it('never sells the old ten-credit offer or an unknown plan',async()=>{
 const api=vi.fn(async()=>({statusCode:200,data:{available:true,creditVersion:1,product:{id:'room_capacity_10',price:199,size:10}}}));
 const billing=createBilling(api,{url:'https://example.test'});
 await expect(billing.purchase('old')).rejects.toThrow('请选择');
 await expect(billing.purchase('year')).rejects.toThrow('已更新');
 expect(api).toHaveBeenCalledTimes(1);
});
