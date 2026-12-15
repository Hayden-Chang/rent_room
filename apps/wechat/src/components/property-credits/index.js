Component({
 properties:{
  fromCreation:Boolean,remaining:Number,authenticated:Boolean,busy:Boolean,pending:Boolean,error:String,
  plans:Array,selected:String,unlimited:Boolean,membership:Object,expiry:String,paidRemaining:Number
 },
 data:{quoted:false},
 observers:{
  'plans, selected'(plans,selected){
   this.setData({quoted:Array.isArray(plans)&&plans.some(item=>item.plan===selected&&item.price>0)});
  }
 },
 methods:{
  select(event){
   const plan=event.currentTarget.dataset.plan;
   if(!this.data.busy&&this.data.membership?.plan!=='lifetime'&&this.data.plans.some(item=>item.plan===plan))this.triggerEvent('select',{plan});
  },
  purchase(){if(!this.data.busy&&this.data.membership?.plan!=='lifetime'&&(!this.data.authenticated||this.data.quoted))this.triggerEvent('purchase');},
  restore(){if(!this.data.busy)this.triggerEvent('restore');}
 }
});
