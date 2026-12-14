import {scheduleMembershipExpiry} from '../../lib/membership.js';
import {withAppShare} from '../../lib/share.js';
import {protectedPage} from '../../lib/auth-page.js';
import {service,attempt,watch,unwatch,confirm,notify} from '../../lib/ui.js';
import {version} from '../../../package.json';
Page(withAppShare(protectedPage({data:{authenticated:false,loginBusy:false,loginError:'',profile:{nickname:'',avatarUrl:''},remaining:0,unlimited:false,settings:{},archived:0,saveError:'',recoveryBlocked:false,version},onLoad(){
  this.profileService=service();
  watch(this);
  this.unwatchCapacity=this.profileService.store.subscribe(()=>this.refreshBalance());
 },
 onShow(){this.visible=true;this.refresh();},
 onHide(){this.visible=false;clearTimeout(this.expiryTimer);},
 onUnload(){this.visible=false;clearTimeout(this.expiryTimer);this.pendingNickname=null;this.unwatchCapacity?.();unwatch(this);},
 refreshBalance(){
  if(!this.visible||this.accountUnloaded||this.profileService!==getApp().service)return;
  const {remaining,unlimited=false,membership}=this.profileService.store.capacity();
  clearTimeout(this.expiryTimer);
  this.expiryTimer=scheduleMembershipExpiry(membership,()=>this.refreshBalance());
  if(remaining!==this.data.remaining||unlimited!==this.data.unlimited)this.setData({remaining,unlimited});
 },
 refresh(){
  const state=service().store.get();
  this.refreshBalance();
  this.setData({authenticated:getApp().auth.isAuthenticated(),profile:service().profile.read(),
   settings:{...state.settings,onboarding:state.xiaoda.enabled},archived:state.houses.filter(house=>house.archived).length,
   recoveryBlocked:service().store.status().blocked,version:wx.getAccountInfoSync?.()?.miniProgram?.version||version});
 },
 async login(){if(this.data.loginBusy)return;this.setData({loginBusy:true,loginError:''});try{if(await getApp().auth.login())wx.reLaunch({url:'/pages/home/index'});else this.setData({loginError:getApp().auth.snapshot().error});}finally{this.setData({loginBusy:false});}},
 chooseAvatar(e){if(!getApp().auth.isAuthenticated()||this.accountUnloaded||this.profileService!==service()||!e.detail.avatarUrl)return;return attempt(()=>{service().profile.saveAvatar(e.detail.avatarUrl);this.refresh();});},
 nicknameChanged(e){
  if(!getApp().auth.isAuthenticated()||this.accountUnloaded||this.profileService!==service())return;
  if(wx.canIUse?.('input.bindnicknamereview')){this.pendingNickname={value:e.detail.value,service:service()};return;}
  return this.saveNickname(e.detail.value);
 },
 nicknameReviewed(e){
  const pending=this.pendingNickname;this.pendingNickname=null;
  if(this.accountUnloaded||!pending||pending.service!==service())return;
  if(e.detail.pass)return this.saveNickname(pending.value);
  this.refresh();notify('昵称未通过检查，请重新选择');
 },
 saveNickname(value){if(this.accountUnloaded||this.profileService!==service())return;return attempt(()=>{try{if(value?.trim())service().profile.saveNickname(value);}finally{this.refresh();}});},
 logout(){return attempt(async()=>{if(await confirm('退出登录','本机记录会保留，再次登录同一微信账号后可继续查看。')){getApp().auth.logout();getApp().pendingImport=null;wx.reLaunch({url:'/pages/home/index'});}});},
 open(e){wx.navigateTo({url:'/pages/'+e.currentTarget.dataset.page+'/index'});},
 workplace(){wx.navigateTo({url:'/pages/workplace/index'});},
 export(){wx.navigateTo({url:'/pages/import/index?mode=export'});},
 importFile(){wx.navigateTo({url:'/pages/import/index'});},
 onboarding(e){attempt(()=>{service().store.change(s=>s.xiaoda.enabled=e.detail.value);this.refresh();});},
 permissions(){attempt(()=>service().api('openSetting'));},retry(){service().store.save();},
 recover(){if(!service().store.status().blocked)return;return attempt(async()=>{if(await confirm('恢复本机记录','将先保留当前文件副本，再恢复上一份成功保存，最近的修改可能无法恢复。')){service().store.recover();this.refresh();notify('已恢复，请核对记录');}});}
})));
