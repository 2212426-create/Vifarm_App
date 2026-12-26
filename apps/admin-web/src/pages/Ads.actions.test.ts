import {test} from 'node:test';import assert from 'node:assert/strict';
import fs from 'node:fs';import vm from 'node:vm';import {transformSync} from 'esbuild';
function harness({budget=100,stale=false,failAudit=false}={}){
 const original={title:'Fixture',description:'',videoUrl:'https://example.invalid/existing.mp4',thumbnail:'https://example.invalid/existing.jpg',advertiserName:'Fixture',advertiserId:'owner',startDate:Date.UTC(2026,0,1),endDate:Date.UTC(2026,0,2),budget:100,priority:1,status:'paused',ctaText:'Open',targetUrl:'https://example.invalid'};
 const records=new Map<string,any>([['ads/a',{...original,...(stale?{budget:200}:{})}]]);
 const ad={id:'a',...original,source:original};let index=0;
 const node=(type:any,props:any,...children:any[])=>({type,props:{...props,children}});
 const states:any={7:[ad],8:false,13:true,14:ad,15:'Fixture',16:'',17:original.videoUrl,18:original.thumbnail,19:'Fixture',20:'2026-01-01',21:'2026-01-02',22:budget,23:1,24:'paused',25:'Open',26:original.targetUrl};
 const react={createElement:node,useState(initial:any){const i=index++;return [i in states?states[i]:typeof initial==='function'?initial():initial,()=>{}];},useEffect(){}};
 const firestore:any={db:{},doc:(...a:any[])=>({id:a[2]??'generated',path:a.length===3?`${a[1]}/${a[2]}`:`${a[0].path}/generated`}),collection:(_:any,path:string)=>({path}),
  updateDoc:async(ref:any,data:any)=>records.set(ref.path,{...records.get(ref.path),...data}),
  runTransaction:async(_:any,callback:any)=>{const pending:any[]=[];await callback({get:async(ref:any)=>({exists:()=>records.has(ref.path),data:()=>records.get(ref.path)}),update:(r:any,d:any)=>pending.push([r.path,{...records.get(r.path),...d}]),set:(r:any,d:any)=>{if(failAudit&&r.path.startsWith('audit_logs/'))throw Error('audit denied');pending.push([r.path,d]);}});pending.forEach(([p,d])=>records.set(p,d));}};
 let helper={};const url=new URL('../lib/adActions.ts',import.meta.url);
 if(fs.existsSync(url)){const m={exports:{}};vm.runInNewContext(transformSync(fs.readFileSync(url,'utf8'),{loader:'ts',format:'cjs'}).code,{module:m,exports:m.exports,URL,Error,Date});helper=m.exports;}
 const m={exports:{} as {Ads:()=>any}};
 vm.runInNewContext(transformSync(fs.readFileSync(new URL('./Ads.tsx',import.meta.url),'utf8'),{loader:'tsx',format:'cjs',define:{'import.meta.env':'{}'}}).code,{module:m,exports:m.exports,localStorage:{getItem:()=>null},alert(){},console:{error(){}},URL,Date,require(name:string){
  if(name==='react')return react;if(name==='firebase/firestore'||name==='../lib/firebase')return firestore;
  if(name==='../lib/adActions')return helper;if(name==='../components/auth-provider')return {useAuth:()=>({user:{uid:'staff',role:'admin',email:null}})};
  if(name==='lucide-react')return new Proxy({},{get:(_,k)=>String(k)});if(name==='clsx')return {clsx:()=>''};throw Error(name);
 }});
 function visit(v:any):any[]{if(Array.isArray(v))return v.flatMap(visit);return v&&typeof v==='object'?[v,...visit(v.props?.children)]:[];}
 const form=visit(m.exports.Ads()).find(x=>x.type==='form');return {records,save:()=>form.props.onSubmit({preventDefault(){}})};
}
test('ad metadata rejects negative budget without writes',async()=>{const h=harness({budget:-1});await h.save();assert.equal(h.records.get('ads/a').budget,100);});
test('stale ad form cannot replace a newer budget',async()=>{const h=harness({stale:true});await h.save();assert.equal(h.records.get('ads/a').budget,200);});
test('ad update rolls back if authenticated audit cannot be written',async()=>{const h=harness({budget:150,failAudit:true});await h.save();assert.equal(h.records.get('ads/a').budget,100);});
