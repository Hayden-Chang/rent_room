import {it,expect} from 'vitest';
import fs from 'node:fs';
import vm from 'node:vm';
import {mockWx} from './helpers/wx.js';
import {localPageFixture} from './helpers/account-fixture.js';

function fixture(){
  const m=mockWx();let app,definition;
  const context=vm.createContext({wx:m.wx,App(v){app=v;},Page(v){definition=v;},getApp:()=>app,console,setTimeout,clearTimeout});
  vm.runInContext(fs.readFileSync('dist/app.js','utf8'),context);app.onLaunch();localPageFixture(app,m.wx,{packs:1});
  app.service.store.change(s=>{s.xiaoda.setup='done';s.xiaoda.legacy=true;});
  const id=app.service.store.add('旧名字');
  const page=()=>{
    vm.runInContext(fs.readFileSync('dist/pages/home/index.js','utf8'),context);
    const home=definition;home.data=JSON.parse(JSON.stringify(home.data));
    home.setData=function(patch,done){Object.assign(this.data,patch);done?.();};
    home.onLoad?.();home.onShow?.();return home;
  };
  return {m,app,id,page:page()};
}

it('prefills the current house name in the rename dialog',async()=>{
  const f=fixture(),modals=[];
  f.m.wx.showModal=options=>{modals.push(options);options.success({confirm:true,content:'  新名字  '});};
  const pending=f.page.manage({currentTarget:{dataset:{id:f.id}},touches:[{clientX:40,clientY:180}]});
  f.page.chooseTouchMenu({detail:{index:0}});
  await pending;
  expect(modals).toHaveLength(1);
  expect(modals[0]).toMatchObject({title:'重命名房源',editable:true,content:'旧名字'});
  expect(f.app.service.store.house(f.id).name).toBe('新名字');
});

it('keeps the current name when the rename dialog is cancelled',async()=>{
  const f=fixture(),modals=[];
  f.m.wx.showModal=options=>{modals.push(options);options.success({confirm:false,content:'不要保存的名字'});};
  const pending=f.page.manage({currentTarget:{dataset:{id:f.id}},touches:[{clientX:40,clientY:180}]});
  f.page.chooseTouchMenu({detail:{index:0}});
  await pending;
  expect(modals[0]).toMatchObject({title:'重命名房源',content:'旧名字'});
  expect(f.app.service.store.house(f.id).name).toBe('旧名字');
});

it('does not rewrite the record when the prefilled name is saved unchanged',async()=>{
  const f=fixture();let writes=0;
  const write=f.m.io.writeFileSync;f.m.io.writeFileSync=(path,value)=>{writes++;return write(path,value);};
  f.m.wx.showModal=options=>options.success({confirm:true,content:'旧名字'});
  const pending=f.page.manage({currentTarget:{dataset:{id:f.id}},touches:[{clientX:40,clientY:180}]});
  f.page.chooseTouchMenu({detail:{index:0}});
  await pending;
  expect(f.app.service.store.house(f.id).name).toBe('旧名字');
  expect(writes).toBe(0);
});
