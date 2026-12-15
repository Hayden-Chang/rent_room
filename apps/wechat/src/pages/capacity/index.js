import {plans,pricedPlans,canCreate,scheduleMembershipExpiry} from '../../lib/membership.js';
import {paymentCancelled} from '../../lib/payment-diagnostics.js';
import {withAppShare} from '../../lib/share.js';
import {protectedPage} from '../../lib/auth-page.js';
import {service,notify} from '../../lib/ui.js';
import {continueHouseAction} from '../../lib/house-intent.js';
Page(withAppShare(protectedPage({
 data:{plans:pricedPlans(),selected:'year',membership:null,unlimited:false,expiry:'',remaining:0,paidRemaining:0,pending:false,busy:false,error:'',configured:false,authenticated:false,intent:null,fromCreation:false},
 onLoad(options){this.hasIntent=options.intent==='1';if(plans.some(item=>item.plan===options.plan))this.setData({selected:options.plan});},
 select({detail}){if(!this.data.busy&&plans.some(item=>item.plan===detail.plan))this.setData({selected:detail.plan});},
 onHide(){clearTimeout(this.expiryTimer);},
 onUnload(){clearTimeout(this.expiryTimer);},
 onShow(){this.refresh();if(!this.data.busy&&this.data.configured)this.refreshEntitlements();},

 refresh(){
  const platform=service(),intent=this.hasIntent?platform.store.get().xiaoda.intent:null;
  const info=platform.store.capacity(),{configured,pending,plans:offers}=platform.billing.snapshot();
  const expires=info.membership?.expiresAt*1000,expiry=expires?new Date(expires):null;
  const pad=value=>String(value).padStart(2,'0');
  clearTimeout(this.expiryTimer);
  this.expiryTimer=scheduleMembershipExpiry(info.membership,()=>{if(!this.accountUnloaded&&platform===getApp().service)this.refresh();});
  this.setData({...info,plans:offers||pricedPlans(),authenticated:getApp().auth.isAuthenticated(),configured,pending,intent,fromCreation:intent?.kind==='create',
    expiry:expiry?expiry.getFullYear()+'年'+(expiry.getMonth()+1)+'月'+expiry.getDate()+'日 '+pad(expiry.getHours())+':'+pad(expiry.getMinutes()):''});
 },
 async refreshEntitlements(){const platform=service();try{const result=await platform.billing.refresh();if(this.accountUnloaded||platform!==getApp().service)return;this.setData({error:''});this.refresh();
   if(this.data.intent&&!result.pending&&canCreate(this.data))this.resume();
  }catch(error){if(!this.accountUnloaded&&platform===getApp().service){this.refresh();this.setData({error:error.message});}}},
 async loginForCapacity(){this.setData({busy:true,error:''});try{
   if(await getApp().auth.login()){
    const platform=service(),url='/pages/capacity/index?plan='+this.data.selected+(this.hasIntent?'&intent=1':'');
    // Clear the previous account's pages, then retain home for the native back button.
    await platform.api('reLaunch',{url:'/pages/home/index'});
    await platform.api('navigateTo',{url});
   }else this.setData({error:getApp().auth.snapshot().error});
  }catch(error){notify(error);}finally{if(!this.accountUnloaded)this.setData({busy:false});}},
 async purchase(){if(this.data.busy)return;if(!getApp().auth.isAuthenticated())return this.loginForCapacity();const platform=service();this.setData({busy:true,error:''});
  try{const selected=this.data.plans.find(item=>item.plan===this.data.selected);
   await platform.billing.purchase(this.data.selected,selected?.price??null);if(this.accountUnloaded||platform!==getApp().service)return;this.refresh();if(!this.data.pending)this.resume();}
  catch(error){if(!paymentCancelled(error))this.setData({error:/确认|退款|未开放|版本|不支持|登录|已更新|已开通|价格暂不可用/.test(error.message||'')?error.message:(platform.billing.snapshot().pending?'支付结果尚未确认，请刷新会员状态；已扣款或等待苹果确认时请勿重新购买':'支付未完成，可以重新购买。')});}
  finally{if(!this.accountUnloaded&&platform===getApp().service){this.refresh();this.setData({busy:false});}}},
 resume(){if(this.resuming||!this.data.intent||!canCreate(this.data))return;this.resuming=true;try{
   continueHouseAction({replace:true});
  }catch(error){this.setData({error:error.message});}finally{this.resuming=false;}},
 async restore(){if(this.data.busy)return;if(!getApp().auth.isAuthenticated())return this.loginForCapacity();this.setData({busy:true,error:''});try{if(!this.data.configured)throw Error('会员暂未开放购买，请稍后再试');await this.refreshEntitlements();}catch(error){this.setData({error:error.message});}finally{this.setData({busy:false});}},
 cancel(){if(this.data.busy)return;const restore=this.data.intent?.kind==='restore';if(this.data.intent)service().store.change(s=>delete s.xiaoda.intent,true);wx[restore?'redirectTo':'switchTab']({url:restore?'/pages/archive/index':'/pages/home/index'});}
})));
