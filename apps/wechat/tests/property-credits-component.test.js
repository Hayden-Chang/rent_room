import {describe,it,expect} from 'vitest';
import fs from 'node:fs';
import vm from 'node:vm';

function fixture(data={}) {
 let definition;
 vm.runInNewContext(fs.readFileSync(new URL('../src/components/property-credits/index.js',import.meta.url),'utf8'),{Component:value=>{definition=value;}});
 const events=[],component={data:{remaining:7,busy:false,pending:false,...data},triggerEvent:(event,detail)=>events.push(detail?{event,detail}:event)};
 return {events,component,act:(name,arg)=>definition.methods[name].call(component,arg)};
}
describe('property credits presentation boundary',()=>{
 it('shows the requested short headline and no extra paragraph beneath purchase',()=>{
  const template=fs.readFileSync(new URL('../src/components/property-credits/index.wxml',import.meta.url),'utf8');
  expect(template).toContain('开通会员，无限房源数量');
  expect(template).not.toMatch(/disclosure|未使用的免费点数|不限新增房源数量<\/view>/);
  expect(template).not.toContain('不自动续费');
  expect(template).toContain('有效期至 {{expiry}}</view>');
  expect(template).toContain('到期后顺延');
  expect(template).toContain("item.days+' 天'");
 });
 it('allows active terms to renew or buy out but never resells lifetime',()=>{
  const controls=fixture({plans:[{plan:'week'}]});
  for(const plan of ['unlisted','week'])controls.act('select',{currentTarget:{dataset:{plan}}});
  expect(controls.events).toEqual([{event:'select',detail:{plan:'week'}}]);
  const active=fixture({unlimited:true,membership:{plan:'week'},plans:[{plan:'lifetime'}]});
  active.act('select',{currentTarget:{dataset:{plan:'lifetime'}}});active.act('purchase');
  expect(active.events).toEqual([{event:'select',detail:{plan:'lifetime'}},'purchase']);
  const permanent=fixture({unlimited:true,membership:{plan:'lifetime'},plans:[{plan:'week'}]});
  permanent.act('select',{currentTarget:{dataset:{plan:'week'}}});permanent.act('purchase');permanent.act('restore');
  expect(permanent.events).toEqual(['restore']);
 });
 it('emits purchase and restore intentions without granting credits',()=>{
  const f=fixture();f.act('purchase');f.act('restore');
  expect(f.events).toEqual(['purchase','restore']);expect(f.component.data.remaining).toBe(7);
 });
 it('keeps purchase and restore available for the zero-credit creation reminder',()=>{
  const f=fixture({remaining:0,fromCreation:true});f.act('purchase');f.act('restore');
  expect(f.events).toEqual(['purchase','restore']);expect(f.component.data.remaining).toBe(0);
 });
 it('routes pending taps to the billing confirmation flow without granting credits',()=>{
  const f=fixture({pending:true});f.act('purchase');f.act('restore');
  expect(f.events).toEqual(['purchase','restore']);expect(f.component.data.remaining).toBe(7);
 });
 it('keeps restore available when no platform price is present',()=>{
  const f=fixture({authenticated:true,quoted:false});f.act('purchase');f.act('restore');
  expect(f.events).toEqual(['restore']);
 });
 it('blocks all conflicting actions while busy',()=>{
  const f=fixture({busy:true});for(const name of ['purchase','restore'])f.act(name);
  expect(f.events).toEqual([]);expect(f.component.data.remaining).toBe(7);
 });
});
