export const plans=[
  {plan:'week',id:'room_member_week',name:'周会员',days:7},
  {plan:'year',id:'room_member_year',name:'年会员',days:365},
  {plan:'lifetime',id:'room_member_lifetime',name:'永久买断',days:null}
];

export function pricedPlans(catalog){
  const entries=Array.isArray(catalog?.plans)?catalog.plans:[];
  return plans.map(item=>{
    const matches=entries.filter(entry=>entry?.id===item.id);
    const offer=matches[0],price=offer?.price;
    if(matches.length!==1||offer.plan!==item.plan||offer.days!==item.days||
       !Number.isSafeInteger(price)||price<=0||price>2147483647)return {...item,price:null,displayPrice:'—'};
    const fen=price%100;
    return {...item,price,displayPrice:'¥'+Math.floor(price/100)+(fen?'.'+String(fen).padStart(2,'0'):'')};
  });
}

export function membershipInfo(credits){
  const member=credits?.membership;
  if(!member)return {unlimited:false,membership:null};
  if(member.plan==='expired'||member.expiresAt*1000<=Date.now())return {unlimited:false,membership:{plan:'expired'},...(credits.paidRemaining!==undefined?{remaining:credits.paidRemaining}:{})};
  return {unlimited:credits.unlimited===true,membership:member};
}

export function scheduleMembershipExpiry(membership,refresh){
  if(!membership?.expiresAt)return;
  return setTimeout(refresh,Math.min(2147483647,Math.max(1,membership.expiresAt*1000-Date.now())));
}

export const canCreate=balance=>balance.unlimited||balance.remaining>0;
