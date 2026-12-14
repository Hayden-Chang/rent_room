import {plans as products,pricedPlans} from '../../../../../src/lib/membership.js';
const plans=pricedPlans({plans:products.map((item,i)=>({...item,price:[600,2400,4800][i]}))});
Page({
 select({detail}){this.setData({selected:detail.plan});},
 data:{plans,selected:'year',membership:null,unlimited:false,fromCreation:false,remaining:2,authenticated:true,busy:false,pending:false,error:'',purchases:0,restores:0},
 purchase(){this.setData({purchases:this.data.purchases+1,busy:true});},
 restore(){this.setData({restores:this.data.restores+1,busy:true});},
 ready(){this.setData({fromCreation:false,remaining:2,authenticated:true,busy:false,pending:false,error:''});},
 shortage(){this.ready();this.setData({fromCreation:true,remaining:0});},
 sufficient(){this.ready();this.setData({fromCreation:true,remaining:10});},
 guest(){this.ready();this.setData({authenticated:false});},
 empty(){this.ready();this.setData({remaining:0});},
 waiting(){this.ready();this.setData({pending:true});},
 failure(){this.ready();this.setData({error:'购买记录暂时无法确认，请稍后重试'});}
});
