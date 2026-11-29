import {showTouchMenu,closeTouchMenu,touchMenuMethods} from '../../lib/touch-menu.js';
import {detailRenderPatch} from '../../lib/detail-render.js';
import {withAppShare} from '../../lib/share.js';
import {protectedPage} from '../../lib/auth-page.js';
import {SPEED_FIELD_ID} from '../../lib/speed-test.js';
import {commuteMode} from '../../lib/commute-fields.js';
import {mediaWithIssues} from '../../lib/issues.js';
import {applyPlace} from '../../lib/places.js';
import {coachSteps,coachMethods} from '../../lib/onboarding.js';
import {stats,formView,houseTopics,rules,fieldView,checklistTargets,issueEntries,MAP_ID,costGroups,addCostField} from '../../lib/model.js';
import {service,attempt,watch,unwatch,prompt,notify,confirm} from '../../lib/ui.js';
Page(withAppShare(protectedPage({data:{touchMenu:null,wheelField:null,id:'',house:null,mediaType:'all',visibleMedia:[],mediaFilters:[{value:'all',label:'全部'},{value:'image',label:'照片'},{value:'video',label:'视频'}],tab:'清单',tabs:['清单','影像','问题','总结'],phases:['全部','房源','现场','询问签约'],phaseLabels:{全部:'全部',房源:'基本情况',现场:'现场检查',询问签约:'费用与合同'},phase:'全部',query:'',filters:[],filterChoices:['未记录','已记录','有问题','有备注','有影像'],showFilters:false,sections:[],issueRows:[],stats:{},saveError:'',restoringTab:false,sheet:'',noteKeyboardHeight:0,noteFocus:false,note:'',noteId:'',noteTitle:'',mediaNoteId:'',coach:0,coachSteps,coachReady:false,coachMissing:false,coachField:null,coachSwiped:false,coachError:'',hideCoach:false,fillPrompt:null,fillAnchor:null,fillStage:'ready',fillHeight:null,fillMinHeight:null},
  ...touchMenuMethods,
  onLoad(options){this.folds={};this.tabPositions={};this.requestedTab='清单';this.switchingTab=false;this.unloaded=false;this.setData({id:options.id||'',coach:0});watch(this);this.refresh();this.initXiaoda();},
  onReady(){if(this.data.coach)this.coachPrepare();else{this.startFilling();this.locateFilling();}},onResize(){closeTouchMenu(this);this.coachScrollAdjusted=false;this.coachLayout();},onShow(){
    this.speedOpening=false;this.commuteOpening=false;this.coachHidden=false;this.commuteRestoreRun=(this.commuteRestoreRun||0)+1;
    const saved=this.commuteReturn;
    if(saved&&saved.platform===service()&&saved.houseId===this.data.id&&service().store.house(this.data.id))return attempt(()=>this.restoreCommute(saved,this.commuteRestoreRun));
    if(this.data.id)this.refresh();if(this.data.coach)this.coachLayout();else if(this.accountPageReady)this.startFilling();
  },onUnload(){closeTouchMenu(this);this.leaveXiaoda();this.clearCoachTimer();this.unloaded=true;this.commuteReturn=null;this.tabPositions={};unwatch(this);},onHide(){closeTouchMenu(this);this.coachHidden=true;this.fillEditing=null;this.noteFocusRun=(this.noteFocusRun||0)+1;this.clearCoachTimer();this.waitFilling();this.dismissSwipe();this.setData({noteKeyboardHeight:0,noteFocus:false,...(this.commuteReturn?{restoringTab:true}:{})});},onPageScroll(e){closeTouchMenu(this);this.fillingScroll(e);if(this.data.coach>=3){this.coachLayout();return;}for(const row of this.selectAllComponents?.('.field-row')||[])row.closeOnScroll();},
  dismissSwipe(){let dismissed=false;for(const row of this.selectAllComponents?.('.field-row')||[]){dismissed=!!(row.data.actions||row.data.offset)||dismissed;row.closeSwipe();}return dismissed;},
  checklistData(h,view){
    const key=JSON.stringify(view),folds=this.folds[key]||{};
    const sections=formView(h,view,folds).map(s=>({...s,rows:s.rows.map(r=>r.map?{...r,location:h.location||null,markers:h.location?[{id:1,...h.location}]:[]}:r)}));
    return {sections,filterOptions:this.data.filterChoices.map(label=>({label,selected:view.filters.includes(label)}))};
  },
  updateChecklist(patch){
    this.inputFilling();
    const h=service().store.house(this.data.id);if(!h){wx.navigateBack();return;}
    const view={phase:this.data.phase,query:this.data.query,filters:this.data.filters,...patch};
    this.setData({...patch,fillMinHeight:null,...this.checklistData(h,view)});
  },
  refresh(patch={},done){const h=service().store.house(this.data.id);if(!h){wx.navigateBack();return;}const view={phase:this.data.phase,query:this.data.query,filters:this.data.filters};
    const next={...patch,house:h,...this.checklistData(h,view),visibleMedia:mediaWithIssues(h).filter(m=>this.data.mediaType==='all'||m.type===this.data.mediaType),stats:stats(h),issueRows:issueEntries(h).map(e=>({...fieldView(h,e.field),category:e.topic.category})),manualIssues:(h.issues||[]).map(i=>({...i,media:h.media.filter(m=>m.issueId===i.id),mediaCount:h.media.filter(m=>m.issueId===i.id).length})),saveError:service().store.status().error};
    const update=detailRenderPatch(this.data,next);
    if(Object.keys(update).length||done)this.setData(update,done);
    if(this.navigationTitle!==h.name){this.navigationTitle=h.name;wx.setNavigationBarTitle({title:h.name});}this.syncFilling();
  },
  retry(){if(service().store.save())this.refresh();},
  fold(e){if(this.dismissSwipe())return;this.inputFilling(e,true);const key=JSON.stringify({phase:this.data.phase,query:this.data.query,filters:this.data.filters});const folds=this.folds[key]||={};const {id,expanded}=e.detail?.id?e.detail:e.currentTarget.dataset;folds[id]=!expanded;this.refresh();},
  phase(e){if(this.dismissSwipe())return;const phase=e.currentTarget.dataset.value;if(phase===this.data.phase)return;this.updateChecklist({phase});},search(e){const query=e.detail.value;if(query===this.data.query)return;this.updateChecklist({query});},
  toggleFilters(){if(this.dismissSwipe())return;this.inputFilling();this.setData({showFilters:!this.data.showFilters},()=>{if(this.data.coach===2)this.coachLayout();});},filter(e){if(this.dismissSwipe())return;const v=e.currentTarget.dataset.value;if(v==='全部'&&!this.data.filters.length)return;this.updateChecklist({filters:v==='全部'?[]:this.data.filters.includes(v)?this.data.filters.filter(x=>x!==v):[...this.data.filters,v]});},
  measureTab(){
    return new Promise(resolve=>{
      const query=this.createSelectorQuery();
      query.selectViewport().scrollOffset();
      query.selectAll('.scroll-anchor').fields({dataset:true,rect:true});
      query.exec(([viewport,rows])=>resolve({scrollTop:viewport?.scrollTop||0,rows:rows||[]}));
    });
  },
  async tab(e){
    const target=e.currentTarget.dataset.value;
    if(this.unloaded||!this.data.tabs.includes(target))return;
    this.requestedTab=target;
    if(this.switchingTab||this.commuteRestoring||target===this.data.tab)return;
    this.inputFilling();this.switchingTab=true;
    try{
      while(!this.unloaded&&this.requestedTab!==this.data.tab){
        const from=this.data.tab,position=await this.measureTab();
        if(this.unloaded)return;
        // Prefer the item crossing the top edge, then nearby surviving items.
        const rows=position.rows.filter(row=>row.dataset?.scrollKey&&row.bottom>row.top);
        const below=rows.filter(row=>row.bottom>0);
        const above=rows.filter(row=>row.bottom<=0).reverse();
        this.tabPositions[from]={scrollTop:position.scrollTop,anchors:[...below,...above].map(row=>({key:row.dataset.scrollKey,top:row.top}))};
        const next=this.requestedTab;
        if(next===from)break;
        this.dismissSwipe();wx.hideKeyboard();
        // Keep the new content invisible until its nonanimated scroll is applied.
        await new Promise(resolve=>this.refresh({tab:next,restoringTab:true},resolve));
        if(this.unloaded)return;
        const saved=this.tabPositions[next],layout=await this.measureTab();
        if(this.unloaded)return;
        let scrollTop=saved?.scrollTop||0;
        const current=new Map(layout.rows.map(row=>[row.dataset?.scrollKey,row]));
        for(const anchor of saved?.anchors||[]){
          const row=current.get(anchor.key);
          if(row&&row.bottom>row.top){scrollTop=layout.scrollTop+row.top-anchor.top;break;}
        }
        await new Promise(resolve=>wx.pageScrollTo({scrollTop:Math.max(0,scrollTop),duration:0,complete:resolve}));
        if(this.unloaded)return;
        await new Promise(resolve=>this.setData({restoringTab:false},resolve));
      }
    }finally{
      this.switchingTab=false;
      if(!this.unloaded&&this.data.restoringTab)this.setData({restoringTab:false});
    }
  },
  answer(e){this.inputFilling(e,true);attempt(()=>{
    const {id,prop,value}=e.detail;service().store.answer(this.data.id,id,prop,value);if(['noCost','none'].includes(prop)){this.refresh();return;}const h=service().store.house(this.data.id);
    const patch={stats:stats(h),'house.address':h.address,'house.location':h.location||null,'house.locationAddress':h.locationAddress||''};
    // Keep the controlled value current when updating issue styling. Replacing
    // whole rows interrupts input; leaving their bound value stale clears on blur.
    const patchRow=(row,path)=>{
      if(row.id!==id)return;
      const next=fieldView(h,row);patch[path+'.problem']=next.problem;
      if(['value','otherText','note'].includes(prop))patch[path+'.'+prop]=next[prop];
    };
    this.data.sections.forEach((section,s)=>section.rows.forEach((row,r)=>{
      patchRow(row,`sections[${s}].rows[${r}]`);
    }));
    this.data.issueRows.forEach((row,r)=>patchRow(row,`issueRows[${r}]`));
    this.setData(patch);this.syncFilling();
  });},
  choose(e){this.inputFilling(undefined,true);attempt(()=>{const h=service().store.house(this.data.id),f=houseTopics(h).flatMap(t=>t.fields).find(f=>f.id===e.detail.id);service().store.answer(h.id,f.id,'value',rules.toggleChoiceValue(f,h.answers[f.id],e.detail.value));this.refresh();});},
  group(e){if(this.dismissSwipe())return;this.inputFilling(undefined,true);const {id,op,value}=e.detail?.id?e.detail:e.currentTarget.dataset;attempt(()=>{service().store.group(this.data.id,id,op,value);const key=JSON.stringify({phase:this.data.phase,query:this.data.query,filters:this.data.filters});(this.folds[key]||={})[id]=true;this.refresh();});},
  action(e){this.inputFilling(undefined,true);return attempt(async()=>{const {id,action}=e.detail,h=service().store.house(this.data.id),f=checklistTargets(h).find(f=>f.id===id);if(!f)throw Error('检查节点不存在');if(action==='flag'){service().store.answer(h.id,id,'issueFlag',!issueEntries(h).some(e=>e.field.id===id));this.refresh();}
    if(action==='wheel'&&!h.archived){wx.hideKeyboard();this.dismissSwipe();this.setData({wheelField:{...f,value:rules.fieldValue(f,h.answers[id])}});}
    if(action==='note')this.openNote({sheet:'note',noteId:id,noteTitle:f.label,note:h.answers[id]?.note||''});
    if(action==='media'){await service().chooseMedia(h.id,id);this.refresh();}
    if(action==='preview')await service().preview(h.media.filter(m=>m.fieldId===id));
    if(action==='speed-test'&&id===SPEED_FIELD_ID&&!h.archived&&!this.speedOpening){this.speedOpening=true;wx.navigateTo({url:'/pages/speed-test/index?id='+encodeURIComponent(h.id),fail:error=>{this.speedOpening=false;notify(error);}});}
    if(action==='commute'&&commuteMode(id)&&!h.archived&&!this.commuteOpening)await this.openCommute(h.id,id);
  });},
  async openCommute(houseId,fieldId){
    this.commuteOpening=true;
    const platform=service();
    try{
      // Capture the current field anchor before navigation; return layout may change.
      const position=await this.measureTab();
      if(!this.commuteVisible(platform)){this.commuteOpening=false;return;}
      const house=platform.store.house(houseId);
      if(this.data.id!==houseId||!house||house.archived||!checklistTargets(house).some(field=>field.id===fieldId)){this.commuteOpening=false;return;}
      const rows=position.rows.filter(row=>row.dataset?.scrollKey&&row.bottom>row.top);
      this.commuteReturn={platform,houseId,scrollTop:position.scrollTop,anchors:[...rows.filter(row=>row.bottom>0),...rows.filter(row=>row.bottom<=0).reverse()].map(row=>({key:row.dataset.scrollKey,top:row.top}))};
      wx.hideKeyboard();
      await platform.api('navigateTo',{url:'/pages/commute/index?id='+encodeURIComponent(houseId)+'&field='+encodeURIComponent(fieldId)});
    }catch(error){this.commuteOpening=false;this.commuteReturn=null;notify(error);}
  },
  commuteVisible(platform){return !this.unloaded&&!this.coachHidden&&this.data.accountReady&&getApp().service===platform;},
  async restoreCommute(saved,run){
    this.commuteRestoring=true;
    const current=()=>this.commuteVisible(saved.platform)&&run===this.commuteRestoreRun;
    try{
      await new Promise(resolve=>this.refresh({restoringTab:true},resolve));
      if(!current())return;
      const layout=await this.measureTab();if(!current())return;
      let scrollTop=saved.scrollTop;
      const rows=new Map(layout.rows.map(row=>[row.dataset?.scrollKey,row]));
      for(const anchor of saved.anchors){const row=rows.get(anchor.key);if(row&&row.bottom>row.top){scrollTop=layout.scrollTop+row.top-anchor.top;break;}}
      await new Promise(resolve=>wx.pageScrollTo({scrollTop:Math.max(0,scrollTop),duration:0,complete:resolve}));
      if(current())this.commuteReturn=null;
    }finally{
      if(run===this.commuteRestoreRun)this.commuteRestoring=false;
      if(current()){
        this.setData({restoringTab:false});
        if(this.requestedTab!==this.data.tab)this.tab({currentTarget:{dataset:{value:this.requestedTab}}});
      }
    }
  },
  closeWheel(){this.setData({wheelField:null},this.fillPending?()=>this.scheduleFilling():undefined);},
  saveWheel(e){attempt(()=>{service().store.answer(this.data.id,e.detail.id,'value',e.detail.value);if(service().store.status().error)throw Error(service().store.status().error);this.closeWheel();this.refresh();});},
  note(e){this.setData({note:e.detail.value});},saveNote(){attempt(()=>{service().store.answer(this.data.id,this.data.noteId,'note',this.data.note);this.close();this.refresh();});},close(){this.noteFocusRun=(this.noteFocusRun||0)+1;this.setData({sheet:'',noteKeyboardHeight:0,noteFocus:false},this.fillPending?()=>this.scheduleFilling():undefined);wx.hideKeyboard?.();},noop(){},
  openNote(patch){
    const run=this.noteFocusRun=(this.noteFocusRun||0)+1;
    // Collapse a keyboard left open by another input before mounting the sheet,
    // so the sheet is not first painted behind it and then pushed up.
    wx.hideKeyboard?.();
    // Mount the fixed native textarea before requesting its keyboard.
    this.setData({...patch,noteKeyboardHeight:0,noteFocus:false},()=>wx.nextTick(()=>{
      if(this.noteFocusRun===run&&!this.unloaded&&!this.coachHidden&&['note','mediaNote'].includes(this.data.sheet)&&!this.data.house?.archived)this.setData({noteFocus:true});
    }));
  },
  maskTap(){
    // Taps on the dim area never discard a note draft, including the tap that
    // lands while the sheet is still opening. Once the keyboard is actually up
    // they only collapse it; 取消/保存 remain the explicit close controls.
    if(['note','mediaNote'].includes(this.data.sheet)){
      if(this.data.noteKeyboardHeight>0){wx.hideKeyboard?.();this.noteBlur();}
      return;
    }
    this.close();
  },
  noteBlur(){this.noteFocusRun=(this.noteFocusRun||0)+1;if(this.data.noteFocus)this.setData({noteFocus:false});},
  noteKeyboard(e){if(this.unloaded||this.coachHidden||!['note','mediaNote'].includes(this.data.sheet))return;const height=Number(e.detail.height);if(!Number.isFinite(height)||height<0)return;if(height!==this.data.noteKeyboardHeight)this.setData({noteKeyboardHeight:height});},
  editMediaNote(e){
    const h=service().store.house(this.data.id),media=h?.media.find(m=>m.id===e.currentTarget.dataset.id);
    if(!media||h.archived)return;
    this.openNote({sheet:'mediaNote',mediaNoteId:media.id,note:media.caption||''});
  },
  saveMediaNote(){return attempt(()=>{
    const caption=this.data.note.trim();if(caption.length>10000)throw Error('备注不能超过 10000 字');
    service().store.edit(this.data.id,h=>{const media=h.media.find(m=>m.id===this.data.mediaNoteId);if(!media)throw Error('影像已移除');media.caption=caption;});
    this.refresh();if(!service().store.status().error)this.close();
  });},
  mediaFilter(e){const mediaType=e.currentTarget.dataset.value;if(mediaType===this.data.mediaType)return;const h=service().store.house(this.data.id);if(!h){wx.navigateBack();return;}this.setData({mediaType,visibleMedia:mediaWithIssues(h).filter(m=>mediaType==='all'||m.type===mediaType)});},
  capture(){if(this.dismissSwipe())return;attempt(async()=>{await service().chooseMedia(this.data.id);this.refresh();});},
  preview(e){if(this.data.touchMenu)return;attempt(()=>service().preview(this.data.visibleMedia,e.currentTarget.dataset.id));},
  mediaManage(e){return attempt(async()=>{if(this.data.house.archived)return;const id=e.currentTarget.dataset.id,media=this.data.house.media.find(m=>m.id===id);if(media?.issueId){this.openIssue({currentTarget:{dataset:{id:media.issueId}}});return;}const res=await showTouchMenu(this,e,[{title:'关联到检查项'},{title:'取消关联'},{title:'移除影像',destructive:true}]);if(!res)return;if(res.tapIndex===0){this.setData({sheet:'link',linkMediaId:id,linkQuery:'',linkFields:checklistTargets(this.data.house).map(f=>({id:f.id,label:f.label}))});}if(res.tapIndex===1)service().store.edit(this.data.id,h=>h.media.find(m=>m.id===id).fieldId='');if(res.tapIndex===2&&await confirm('移除影像','将从房源中移除。原备份不受影响。'))service().store.edit(this.data.id,h=>h.media=h.media.filter(m=>m.id!==id));this.refresh();});},
  linkSearch(e){const q=e.detail.value;this.setData({linkQuery:q,linkFields:checklistTargets(this.data.house).filter(f=>f.label.includes(q)).map(f=>({id:f.id,label:f.label}))});},
  linkMedia(e){attempt(()=>{service().store.edit(this.data.id,h=>h.media.find(m=>m.id===this.data.linkMediaId).fieldId=e.currentTarget.dataset.id);this.close();this.refresh();});},
  selectPlace(e){attempt(()=>{service().store.edit(this.data.id,h=>applyPlace(h,e.detail,MAP_ID));this.refresh();});},
  addIssue(){if(this.dismissSwipe()||this.data.house.archived)return;attempt(()=>service().api('navigateTo',{url:'/pages/issue/index?id='+encodeURIComponent(this.data.id)}));},
  previewIssueMedia(e){return attempt(()=>{const h=service().store.house(this.data.id),{issueId,id}=e.currentTarget.dataset;const media=h.media.filter(m=>m.issueId===issueId);if(media.some(m=>m.id===id))return service().preview(media,id);});},
  openIssue(e){if(this.dismissSwipe())return;attempt(()=>service().api('navigateTo',{url:'/pages/issue/index?id='+encodeURIComponent(this.data.id)+'&issueId='+encodeURIComponent(e.currentTarget.dataset.id)}));},
  resolve(e){if(this.dismissSwipe())return;attempt(()=>{service().store.edit(this.data.id,h=>{const i=h.issues.find(i=>i.id===e.currentTarget.dataset.id);i.resolved=!i.resolved;});this.refresh();});},
  decision(e){if(this.dismissSwipe())return;attempt(()=>{const value=e.currentTarget.dataset.value;service().store.edit(this.data.id,h=>h.decision=h.decision===value?'':value);this.setData({'house.decision':service().store.house(this.data.id).decision});});},
  summary(e){attempt(()=>service().store.edit(this.data.id,h=>h.summary=e.detail.value));},
  addCost(e){
    if(this.addingCost||this.dismissSwipe()||service().store.house(this.data.id)?.archived)return;
    const groupId=e.currentTarget.dataset.groupId;if(!Object.keys(costGroups).includes(groupId))return;
    this.addingCost=true;
    return attempt(async()=>{try{
      const label=await prompt('添加'+costGroups[groupId],'填写费用名称');if(!label||this.unloaded)return;
      service().store.edit(this.data.id,h=>addCostField(h,groupId,label));
      const h=service().store.house(this.data.id),category=houseTopics(h).find(t=>t.path?.some(p=>p.id===groupId)).category;
      const view={phase:this.data.phase,query:'',filters:[]},folds=this.folds[JSON.stringify(view)]||={};folds[category]=true;folds[groupId]=true;
      this.updateChecklist(view);this.refresh();
    }finally{this.addingCost=false;}});
  },
  export(){wx.navigateTo({url:'/pages/import/index?mode=export&id='+encodeURIComponent(this.data.id)});},
  top(){this.inputFilling();this.dismissSwipe();wx.pageScrollTo({scrollTop:0,duration:200});},
  ...coachMethods,
})));
