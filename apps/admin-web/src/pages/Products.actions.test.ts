import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

function harness({stale=false, role='admin', failAudit=false}={}) {
  const original={name:'Fixture',sellerId:'seller',status:'hidden',moderationStatus:'pending',listedPrice:1000,variants:[]};
  const records=new Map<string,any>([['products/p',{...original,...(stale?{listedPrice:2000}:{})}]]);
  let index=0;
  const node=(type:any,props:any,...children:any[])=>({type,props:{...props,children}});
  const react={useState(value:any){const i=index++;return [i===0?[{id:'p',...original,source:original,sellerName:'Fixture',category:'Test',region:'Test',saleType:'fixed_price',referencePrice:1000}]:value,()=>{}];},useEffect(){}};
  const ref=(...args:any[])=>({id:args[2]??'generated',path:args.length===3?`${args[1]}/${args[2]}`:`${args[0].path}/generated`});
  const firestore:any={db:{},doc:ref,collection:(_:any,path:string)=>({path}),updateDoc:async(r:any,data:any)=>records.set(r.path,{...records.get(r.path),...data}),
    runTransaction:async(_:any,callback:any)=>{const writes:any[]=[];await callback({get:async(r:any)=>({exists:()=>records.has(r.path),data:()=>records.get(r.path)}),update:(r:any,d:any)=>writes.push([r.path,{...records.get(r.path),...d}]),set:(r:any,d:any)=>{if(failAudit)throw Error('audit denied');writes.push([r.path,d]);}});writes.forEach(([p,d])=>records.set(p,d));}};
  let helper={};const url=new URL('../lib/productActions.ts',import.meta.url);
  if(fs.existsSync(url)){const m={exports:{}};vm.runInNewContext(transformSync(fs.readFileSync(url,'utf8'),{loader:'ts',format:'cjs'}).code,{module:m,exports:m.exports,Error,Date});helper=m.exports;}
  const m={exports:{} as {Products:()=>any}};
  vm.runInNewContext(transformSync(fs.readFileSync(new URL('./Products.tsx',import.meta.url),'utf8'),{loader:'tsx',format:'cjs'}).code,{module:m,exports:m.exports,React:{createElement:node},alert(){},console:{error(){}},prompt:()=> 'Fixture reason',require(name:string){
    if(name==='react')return react;if(name==='firebase/firestore'||name==='../lib/firebase')return firestore;
    if(name==='../components/auth-provider')return {useAuth:()=>({user:{uid:'staff',role,email:'fixture@example.invalid'}})};
    if(name==='../lib/productActions')return helper;if(name==='lucide-react')return new Proxy({},{get:(_,k)=>String(k)});throw Error(name);
  }});
  function visit(v:any):any[]{if(Array.isArray(v))return v.flatMap(visit);return v&&typeof v==='object'?[v,...visit(v.props?.children)]:[];}
  const buttons=visit(m.exports.Products()).filter(x=>x.type==='button'&&visit(x.props.children).some(y=>y.type==='CheckCircle'));
  return {records,approve:buttons[0]?.props.onClick};
}
test('product approval preserves seller-hidden status',async()=>{const h=harness();await h.approve();assert.equal(h.records.get('products/p').status,'hidden');assert.equal(h.records.get('products/p').moderationStatus,'approved');});
test('stale product approval cannot approve unseen seller edits',async()=>{const h=harness({stale:true});await h.approve();assert.equal(h.records.get('products/p').moderationStatus,'pending');assert.equal(h.records.get('products/p').listedPrice,2000);});
test('product action rolls back when audit fails',async()=>{const h=harness({failAudit:true});await h.approve();assert.equal(h.records.get('products/p').moderationStatus,'pending');});
test('viewer and ordinary user have no product moderation controls',()=>{for(const role of ['viewer','user'])assert.equal(harness({role}).approve,undefined);});
