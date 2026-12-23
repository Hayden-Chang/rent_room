import {withAppShare} from '../../lib/share.js';
import {protectedPage} from '../../lib/auth-page.js';
import {comparison,houseTopics} from '../../lib/model.js';
import {service,attempt,notify} from '../../lib/ui.js';

// Only shorten questions whose answers can still be read without the question.
const judgments=new Map([
 ['通勤时间合理',['通勤','合理','不合理']],
 ['自然采光充足',['采光','充足','不足']],
 ['隔音与噪音正常',['隔音与噪音','正常','偏差']],
 ['生活配套方便',['生活配套','方便','不方便']],
 ['回家路线安全',['回家路线','安全','有隐患']],
 ['隐蔽位置无渗水或霉斑',['隐蔽处渗水或霉斑','未发现','有']]
]);
function judgment(field){
 if(!field||field.fact||(field.role!=='inspection-check'&&field.badValue!=='否'))return;
 const {label}=field;
 if(judgments.has(label))return judgments.get(label);
 if(label.endsWith('正常'))return [label.slice(0,-2),'正常','异常'];
}
function resultRows(houses,differences){
 const fields=new Map(houses.flatMap(h=>houseTopics(h).flatMap(t=>t.fields.map(f=>[f.id,f]))));
 return comparison(houses,differences).map(row=>{
  const words=judgment(fields.get(row.id));
  const cells=row.values.map((text,column)=>{
   const id=houses[column].id;
   if(words&&text==='是')return {id,text:'✓ '+words[1],tone:'good'};
   if(words&&text==='否')return {id,text:'✗ '+words[2],tone:'bad'};
   const tone=text==='未填写'||text==='不涉及'?'muted':'';
   return {id,text,tone,measure:!tone&&(text.length>8||text.includes('\n'))};
  });
  return {...row,label:words?.[0]||row.label,cells,different:new Set(row.values).size>1};
 });
}

Page(withAppShare(protectedPage({
 data:{houses:[],selected:[],comparing:false,differences:false,rows:[]},
 onShow(){
  const houses=service().store.get().houses.filter(h=>!h.archived).map(h=>({
   id:h.id,name:h.name,decision:h.decision,cover:h.media.find(m=>m.type==='image')?.path||'',
   rent:h.answers.f1_6?.value||'—',area:h.answers.f1_3?.value||'—'
  }));
  const selected=this.data.selected.filter(id=>houses.some(h=>h.id===id));
  this.setData({houses,selected,comparing:false});
 },
 toggle(e){const id=e.currentTarget.dataset.id,selected=this.data.selected;if(!selected.includes(id)&&selected.length===3){notify('最多对比 3 套房源');return;}this.setData({selected:selected.includes(id)?selected.filter(x=>x!==id):[...selected,id]});},
 compare(){
  attempt(()=>{
   const houses=this.data.selected.map(id=>service().store.house(id));
   const rows=resultRows(houses,this.data.differences);
   const compared=houses.map(({id,name})=>({id,name}));
   this.setData({rows,compared,comparing:true},()=>this.measureText());
  });
 },
 // Measure the unconstrained inner text, not the two-line clipping wrapper.
 measureText(){
  if(!this.data.comparing||!wx.createSelectorQuery)return;
  const rows=this.data.rows;
  if(!rows.some(r=>r.cells.some(c=>c.measure)))return;
  const query=wx.createSelectorQuery();
  query.selectAll('.measure-copy').fields({size:true,dataset:true,computedStyle:['lineHeight']});
  query.exec(([nodes])=>{
   if(!this.data.comparing||this.data.rows!==rows||this.accountUnloaded)return;
   const patch={};
   for(const node of nodes||[]){
    const {row,column}=node.dataset,cell=rows[row]?.cells[column];
    if(!cell)continue;
    const foldable=node.height>2*parseFloat(node.lineHeight)+1;
    if(foldable!==!!cell.foldable)patch['rows['+row+'].cells['+column+'].foldable']=foldable;
   }
   if(Object.keys(patch).length)this.setData(patch);
  });
 },
 onResize(){this.measureText();},
 toggleText(e){
  const {row,column}=e.currentTarget.dataset,cell=this.data.rows[row]?.cells[column];
  if(cell?.foldable)this.setData({['rows['+row+'].cells['+column+'].expanded']:!cell.expanded});
 },
 differences(e){this.setData({differences:e.detail.value});this.compare();},back(){this.setData({comparing:false});}
})));
