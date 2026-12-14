import {it,expect,vi} from 'vitest';
import {apiUrl} from '../scripts/api-config.mjs';
import {createBilling} from '../src/lib/billing.js';
import {plans} from '../src/lib/membership.js';

it('loads the public membership catalog from the default login service and stays offline with an empty override',async()=>{
 const api=vi.fn(async()=>({statusCode:200,data:{available:true,creditVersion:1,plans:plans.map((item,i)=>({...item,price:700+i})),capacity:{version:2,freeLimit:2}}}));
 const billing=createBilling(api,{url:apiUrl()});
 expect(await billing.refreshRules()).toMatchObject({available:true,freeLimit:2});
 expect(api).toHaveBeenCalledWith('request',expect.objectContaining({
  url:'https://api.keeline.xyz/api/rent-room/catalog',method:'GET',
  header:{'content-type':'application/json','x-rent-room-capacity-version':'3'}
 }));
 const offline=createBilling(api,{url:apiUrl('')});
 expect(await offline.refreshRules()).toMatchObject({configured:false,available:false});
 await expect(offline.purchase('year')).rejects.toThrow('未开放');
 expect(api).toHaveBeenCalledTimes(1);
});

it('only embeds an HTTPS capacity endpoint without credentials in the client build',()=>{
 expect(apiUrl('')).toBe('');expect(apiUrl(' https://api.example.com/api/rent-room/ ')).toBe('https://api.example.com/api/rent-room');
 for(const value of ['http://api.example.com','https://user:secret@api.example.com','https://api.example.com?key=secret','https://api.example.com#key','https://[broken','https://api.exa\nmple.com'])expect(()=>apiUrl(value)).toThrow();
});
