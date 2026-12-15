import {migrateXiaoda} from './xiaoda-state.js';
import {updateGuidance} from './xiaoda-flow.js';
import {emptyState,clone,validateState,freshHouse,updateAnswer,updateGroup,mergeElectricity,migrateTopFloor,syncElevatorPresence} from './model.js';
import {initializeCredits,bindCredits,creditsInfo,assertCredits,spendCredit} from './property-credits.js';
import {withCreditStorage} from './credit-storage.js';
import {exampleHouses} from './example-houses.js';

export function createStore(adapter,{getPacks=()=>0,getFreeLimit=()=>1,getCreditAccount=()=>'local',getMembership=()=>null,onHouseCreated=()=>{},spendCreation=null,firstVisit=false,exampleLanguage='zh-Hans'}={}) {
  adapter=withCreditStorage(adapter);
  let state=emptyState(),blocked=false,error='',revision=0,seeded=false;const listeners=new Set();
  const migrate=h=>syncElevatorPresence(mergeElectricity(migrateTopFloor(h)));
  // firstVisit must come from installation history, never from the house count.
  // Only null means a missing file; an existing empty/corrupt file is not new use.
  try {const raw=adapter.read();if(raw){state=migrateXiaoda(validateState(JSON.parse(raw)));state.houses.forEach(migrate);state.version=2;state.settings={...emptyState().settings,...state.settings};}else if(firstVisit&&raw===null){const examples=exampleHouses(exampleLanguage);adapter.prepareExamples?.(examples);state.houses=examples;seeded=true;}initializeCredits(state,getPacks(),getFreeLimit(),getCreditAccount());}
  catch(e){blocked=true;error='已有记录读取失败，未覆盖原文件。请前往设置尝试恢复。';}
  function emit(){for(const f of listeners)f({error,blocked,revision});}
  function save(options){if(blocked){emit();return false;}try{if(adapter.writeState)adapter.writeState(state,options);else adapter.write(JSON.stringify(state),options);error='';emit();return true;}catch(e){error='保存失败，输入仍保留在本次会话。请重试或立即导出备份。';emit();return false;}}
  function commit(prior,draft,mustSave){updateGuidance(prior,draft);draft.updatedAt=new Date().toISOString();state=draft;revision++;if(!save()&&mustSave){state=prior;emit();throw Error('保存失败，操作未生效，请稍后重试');}return state;}
  function change(fn,mustSave=false){if(blocked)throw Error(error);const prior=state,draft=clone(state);fn(draft);return commit(prior,draft,mustSave);}
  function edit(id,fn,mustSave=false){
    if(blocked)throw Error(error);
    const prior=state,index=prior.houses.findIndex(h=>h.id===id),house=prior.houses[index];
    if(!house)throw Error('房源不存在');if(house.archived)throw Error('归档房源只读，请先还原');
    // Only this house is writable. Retain other immutable snapshots so editing
    // one filled record does not clone every saved template, answer and photo.
    const draft={...prior,houses:[...prior.houses]};draft.houses[index]=clone(house);
    fn(draft.houses[index]);return commit(prior,draft,mustSave);
  }
  if(seeded)save();
  function capacity(){
    if(blocked)return {used:state.houses.filter(h=>!h.archived).length,limit:0,remaining:0,over:0,packs:0};
    const member=getMembership(),info=creditsInfo(state,getPacks(),getFreeLimit(),getCreditAccount(),!!member);
    if(!member)return info;
    const unlimited=member.lifetime===true||member.expiresAt>Date.now();
    return {...info,remaining:unlimited?0:info.remaining,unlimited};
  }
  function checkCapacity(additional=1){
    if(blocked)throw Error(error);
    if(!getMembership())return assertCredits(state,getPacks(),getFreeLimit(),getCreditAccount(),additional);
    if(!Number.isSafeInteger(additional)||additional<0)throw Error('新增房源数量无效');
    const info=capacity();
    if(additional>info.remaining&&!info.unlimited)throw Object.assign(Error('房源点数不足，请先开通会员'),{code:'HOUSE_CAPACITY',additional});
    return info;
  }
  function spend(state){
    if(spendCreation)return spendCreation();
    const member=getMembership();
    if(member&&(member.lifetime===true||member.expiresAt>Date.now()))return;
    spendCredit(state,getPacks(),getFreeLimit(),getCreditAccount(),!!member);
  }
  return {
    get:()=>state,status:()=>({error,blocked,revision}),subscribe(fn){listeners.add(fn);return()=>listeners.delete(fn);},save,change,edit,
    house:id=>state.houses.find(h=>h.id===id),
    capacity,checkCapacity,refreshCapacity:emit,
    bindCreditAccount(account){return change(s=>bindCredits(s,account),true);},
    add(name,configure=()=>{}){let id;change(s=>{spend(s);const h=freshHouse(name,{templates:s.settings.templates,selectedTemplate:s.settings.selectedTemplate});configure(h);id=h.id;s.houses.push(h);delete s.xiaoda.intent;s.xiaoda.returnGuide=false;if(!s.xiaoda.firstHouseId&&!s.xiaoda.legacy){s.xiaoda.firstHouseId=id;}onHouseCreated(s);},true);return id;},
    answer(id,field,prop,value){return edit(id,h=>updateAnswer(h,field,prop,value));},
    group(id,group,operation,value){return edit(id,h=>updateGroup(h,group,operation,value));},
    archive(id,value){return change(s=>{const h=s.houses.find(h=>h.id===id);if(!h)throw Error('房源不存在');h.archived=value;},true);},
    remove(id){if(blocked)throw Error(error);const h=state.houses.find(h=>h.id===id);if(!h?.archived)throw Error('请先归档房源');const prior=state;state={...clone(state),houses:state.houses.filter(h=>h.id!==id),updatedAt:new Date().toISOString()};if(!save()){state=prior;emit();throw Error('删除未保存，房源和影像已保留，请稍后重试');}revision++;emit();return state;},
    recover(){const old=adapter.previous();if(!old)throw Error('没有可恢复的保存版本');const recovered=migrateXiaoda(validateState(JSON.parse(old)));recovered.houses.forEach(migrate);if(state._creditCreation)recovered._creditCreation=state._creditCreation;const credits=adapter.recoverCredits?.()||state.propertyCredits;if(credits)recovered.propertyCredits=clone(credits);initializeCredits(recovered,getPacks(),getFreeLimit(),getCreditAccount());adapter.preserveCorrupt();const prior=state,wasBlocked=blocked;state={...emptyState(),...recovered,version:2,settings:{...emptyState().settings,...recovered.settings}};blocked=false;if(!save({keepPrevious:true})){state=prior;blocked=wasBlocked;error='恢复未保存，原文件已保留，请稍后重试。';emit();throw Error(error);}revision++;emit();},
    import(houses,replaceIds=[]){change(s=>{
      const replacements=new Set(replaceIds);
      if(replacements.size!==replaceIds.length||replaceIds.some(id=>!s.houses.some(h=>h.id===id)||!houses.some(h=>h.id===id)))throw Error('待覆盖房源已变化，请重新选择');
      if(houses.some(h=>s.houses.some(old=>old.id===h.id)&&!replacements.has(h.id)))throw Error('已有相同编号的房源，请选择覆盖或新增副本');
      const incoming=new Map(clone(houses).map(migrate).map(h=>[h.id,h]));
      if(incoming.size!==houses.length)throw Error('导入房源编号重复');
      s.houses=s.houses.map(h=>replacements.has(h.id)?incoming.get(h.id):h).concat([...incoming.values()].filter(h=>!replacements.has(h.id)));
      validateState(s);
    },true);}
  };
}
