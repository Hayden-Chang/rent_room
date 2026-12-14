const weekly=600;
export const plans=[
  {plan:'week',id:'room_member_week',name:'周会员',price:weekly,days:7},
  {plan:'year',id:'room_member_year',name:'年会员',price:weekly*4,days:365},
  {plan:'lifetime',id:'room_member_lifetime',name:'永久买断',price:weekly*8,days:null}
].map(item=>({...item,displayPrice:'¥'+item.price/100}));

export function matchesCatalog(catalog,item){
  return Array.isArray(catalog.plans)&&catalog.plans.some(entry=>entry?.id===item.id&&
    entry.plan===item.plan&&entry.price===item.price&&entry.days===item.days);
}

export function membershipInfo(credits){
  const member=credits?.membership;
  if(!member)return {unlimited:false,membership:null};
  if(member.plan==='expired'||member.expiresAt*1000<=Date.now())return {unlimited:false,membership:{plan:'expired'}};
  return {unlimited:credits.unlimited===true,membership:member};
}

export function scheduleMembershipExpiry(membership,refresh){
  if(!membership?.expiresAt)return;
  return setTimeout(refresh,Math.min(2147483647,Math.max(1,membership.expiresAt*1000-Date.now())));
}

export const canCreate=balance=>balance.unlimited||balance.remaining>0;
