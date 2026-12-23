import {it,expect,vi} from 'vitest';
import fs from 'node:fs';
import vm from 'node:vm';
import {exampleHouses} from '../src/lib/example-houses.js';
import {freshHouse,updateAnswer} from '../src/lib/model.js';
import {applyPageData} from './helpers/page-data.js';

function results(houses=exampleHouses()){
  let page;
  const queries=[];
  const store={get:()=>({houses}),house:id=>houses.find(h=>h.id===id)};
  const wx={showToast:vi.fn(),createSelectorQuery:()=>({
    selectAll(){return this;},fields(){return this;},exec(callback){queries.push(callback);}
  })};
  vm.runInNewContext(fs.readFileSync('dist/pages/compare/index.js','utf8'),{
    Page:p=>page=p,wx,getApp:()=>({service:{store},auth:{scope:'guest'}})
  });
  page.setData=function(patch,done){applyPageData(this.data,patch);done?.();};
  page.onLoad();page.onShow();
  const toggle=id=>page.toggle({currentTarget:{dataset:{id}}});
  houses.slice(0,2).forEach(h=>toggle(h.id));
  page.compare();
  const row=id=>page.data.rows.find(r=>r.id===id);
  return {page,row,toggle,queries,wx,filter:value=>page.differences({detail:{value}})};
}

it('displays short judgments for the two example homes without changing their raw differences',()=>{
  const homes=exampleHouses(),saved=JSON.stringify(homes);
  const {page,row,filter}=results(homes);
  expect(page.data.differences).toBe(false);
  filter(true);
  expect(page.data.rows).toHaveLength(9);
  for(const [id,label,first,second] of [
    ['simple_01','通勤','✓ 合理','✗ 不合理'],
    ['simple_11','采光','✗ 不足','✓ 充足'],
    ['simple_13','隔音与噪音','✗ 偏差','✓ 正常']
  ]){
    expect(row(id).label).toBe(label);
    expect(row(id).cells.map(c=>c.text)).toEqual([first,second]);
    expect(row(id).cells.map(c=>c.tone)).toEqual(row(id).values.map(v=>v==='是'?'good':'bad'));
  }
  expect(row('simple_01').values).toEqual(['是','否']);
  expect(row('f1_6').cells.map(c=>c.text)).toEqual(['2800','3600']);
  expect(row('f1_5')).toBeUndefined();
  expect(JSON.stringify(homes)).toBe(saved);
});

it('keeps factual yes/no and zero neutral and distinguishes missing, absent and inapplicable values',()=>{
  const homes=exampleHouses();
  for(const [index,value] of ['是','否'].entries())updateAnswer(homes[index],'f1_top','value',value);
  updateAnswer(homes[0],'f1_6','value','0');
  updateAnswer(homes[0],'simple_42','value','没有');
  const {row,filter}=results(homes);
  expect(row('f1_top').cells).toMatchObject([{text:'是',tone:''},{text:'否',tone:''}]);
  expect(row('f1_6').cells[0]).toMatchObject({text:'0',tone:''});
  expect(row('f1_5').cells[0]).toMatchObject({text:'未填写',tone:'muted'});
  expect(row('f16_0').cells[0]).toMatchObject({text:'不涉及',tone:'muted'});
  expect(row('simple_42').cells).toMatchObject([{text:'没有',tone:''},{text:'✓ 正常',tone:'good'}]);
  filter(true);
  expect(row('f1_top').different).toBe(true);
  filter(false);
  expect(row('f16_0').values).toEqual(['不涉及','不涉及']);
});

it('keeps column order and the three-house limit on return and across different templates',()=>{
  const homes=[...exampleHouses(),freshHouse('第三套'),freshHouse('第四套')];
  const {page,toggle,filter,row,wx}=results(homes);
  page.back();toggle(homes[2].id);toggle(homes[3].id);
  expect(wx.showToast.mock.calls.at(-1)[0].title).toContain('最多对比 3 套');
  page.compare();filter(true);
  expect(page.data.compared.map(h=>h.id)).toEqual(homes.slice(0,3).map(h=>h.id));
  expect(row('simple_11').cells.map(c=>c.text)).toEqual(['✗ 不足','✓ 充足','不涉及']);
  page.back();
  expect(page.data.selected).toEqual(homes.slice(0,3).map(h=>h.id));
});

it('expands only a measured overflowing cell and ignores measurements of an old result set',()=>{
  const {page,row,filter,queries}=results();
  const summaryIndex=()=>page.data.rows.findIndex(r=>r.id==='summary');
  const metrics=()=>[60,40].map((height,column)=>({dataset:{row:summaryIndex(),column},height,lineHeight:'20px'}));
  const stale=queries.shift(),old=metrics();
  filter(true);
  expect(queries).toHaveLength(1);
  stale([old]);
  expect(row('summary').cells.some(c=>c.foldable)).toBe(false);
  queries.shift()([metrics()]);
  expect(row('summary').cells.map(c=>!!c.foldable)).toEqual([true,false]);
  const event={currentTarget:{dataset:{row:summaryIndex(),column:0}}};
  page.toggleText(event);
  expect(row('summary').cells[0].expanded).toBe(true);
  expect(row('summary').cells[0].text).toBe(row('summary').values[0]);
  page.toggleText(event);
  expect(row('summary').cells[0].expanded).toBe(false);
  page.onResize();
  queries.shift()([[{...metrics()[0],height:40}]]);
  expect(row('summary').cells[0].foldable).toBe(false);
});

it('retains selection and the empty state when hiding every identical row',()=>{
  const {page,filter}=results([freshHouse('甲'),freshHouse('乙')]);
  filter(true);
  expect(page.data.rows).toEqual([]);
  expect(page.data.comparing).toBe(true);
  filter(false);
  expect(page.data.rows.length).toBeGreaterThan(0);
  expect(page.data.selected).toHaveLength(2);
});

it('clips the wrapper only, keeping natural text height measurable after resizing',()=>{
  const styles=fs.readFileSync('dist/pages/compare/index.wxss','utf8');
  const rule=styles.match(/\.collapsed\s*\{([^}]+)\}/)[1];
  expect(rule).toContain('overflow:hidden');
  expect(rule).not.toContain('line-clamp');
  const markup=fs.readFileSync('dist/pages/compare/index.wxml','utf8');
  expect(markup).toMatch(/collapsed[^>]+>\s*<view [^>]*measure-copy/);
});

it('keeps a sticky header and label column and makes the third home discoverable on narrow screens',()=>{
  const markup=fs.readFileSync('dist/pages/compare/index.wxml','utf8');
  const styles=fs.readFileSync('dist/pages/compare/index.wxss','utf8');
  expect(markup).toContain('左右滑动查看');
  expect(styles).toMatch(/\.tr\.th\{[^}]*position:sticky;top:0/);
  expect(styles).toMatch(/\.label-cell\{[^}]*position:sticky;left:0/);
  expect(styles).toMatch(/\.table\.three\{[^}]*max-width:calc\(150% - /);
});
