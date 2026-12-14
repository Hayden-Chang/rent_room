Component({
 properties:{
  fromCreation:Boolean,remaining:Number,authenticated:Boolean,busy:Boolean,pending:Boolean,error:String,
  plans:Array,selected:String,unlimited:Boolean,membership:Object,expiry:String
 },
 methods:{
  select(event){
   const plan=event.currentTarget.dataset.plan;
   if(!this.data.busy&&!this.data.unlimited&&this.data.plans.some(item=>item.plan===plan))this.triggerEvent('select',{plan});
  },
  purchase(){if(!this.data.busy&&!this.data.unlimited)this.triggerEvent('purchase');},
  restore(){if(!this.data.busy)this.triggerEvent('restore');}
 }
});
