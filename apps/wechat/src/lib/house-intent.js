import {navigate} from './navigation.js';
import {service,notify} from './ui.js';
const uid=()=>Date.now().toString(36)+Math.random().toString(36).slice(2);

export function beginHouseAction(kind,houseId='') {
  service().store.change(s=>s.xiaoda.intent={id:uid(),kind,houseId,packs:service().billing.snapshot().packs},true);
  if(kind==='restore'||service().store.capacity().remaining)return continueHouseAction();
  navigate('navigateTo',{url:'/pages/capacity/index?intent=1'});
}
export function continueHouseAction({replace=false}={}) {
  const store=service().store,intent=store.get().xiaoda.intent;if(!intent)return false;
  const info=store.capacity();
  if(intent.kind==='create'&&!info.remaining)throw Error('房源点数不足，请先购买房源点数');
  if(intent.kind==='create'){
    navigate(replace?'redirectTo':'navigateTo',{url:'/pages/new-house/index'});return true;
  }
  if(intent.kind==='restore'){
    store.change(s=>{const h=s.houses.find(h=>h.id===intent.houseId);if(!h)throw Error('房源不存在');h.archived=false;delete s.xiaoda.intent;},true);
    notify('房源已恢复。');if(replace)navigate('redirectTo',{url:'/pages/archive/index'});return true;
  }
  return false;
}
