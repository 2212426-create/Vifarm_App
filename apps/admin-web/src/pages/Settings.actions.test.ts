import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

function harness(failAudit = false, role = 'admin') {
  const records = new Map<string, any>([['users/target', {role:'user', status:'active'}], ['users/staff', {role, status:'active'}]]);
  let index = 0;
  const node = (type:any, props:any, ...children:any[]) => ({type, props:{...props, children}});
  const react = {useState(initial:any) {const i=index++; return [i===3?'target':initial, ()=>{}];}, useEffect(){}};
  const firestore:any = {
    db:{}, Timestamp:{now:()=>1},
    collection:(_:any,path:string)=>({path}),
    doc:(...args:any[])=>({path:args.length===3?`${args[1]}/${args[2]}`:`${args[0].path}/generated`}),
    updateDoc:async(ref:any,data:any)=>{records.set(ref.path,{...records.get(ref.path),...data});},
    addDoc:async(ref:any,data:any)=>{if(failAudit || data.adminUid!=='staff') throw Error('audit denied');records.set(ref.path+'/generated',data);},
    runTransaction:async(_:any,callback:any)=>{
      const writes:any[]=[];
      await callback({get:async(ref:any)=>({exists:()=>records.has(ref.path),data:()=>records.get(ref.path)}),
        update:(ref:any,data:any)=>writes.push([ref.path,{...records.get(ref.path),...data}]),
        set:(ref:any,data:any)=>{if(failAudit)throw Error('audit denied');writes.push([ref.path,data]);}});
      writes.forEach(([path,data])=>records.set(path,data));
    },
  };
  const helpers:any={};
  for(const name of ['staffActions']) {
    const url=new URL(`../lib/${name}.ts`,import.meta.url);
    if(fs.existsSync(url)){
      const m={exports:{}};
      vm.runInNewContext(transformSync(fs.readFileSync(url,'utf8'),{loader:'ts',format:'cjs'}).code,{module:m,exports:m.exports,require:()=>firestore,Error,Date});
      helpers[`../lib/${name}`]=m.exports;
    }
  }
  const m={exports:{} as {Settings:()=>any}};
  vm.runInNewContext(transformSync(fs.readFileSync(new URL('./Settings.tsx',import.meta.url),'utf8'),{loader:'tsx',format:'cjs'}).code,{
    module:m,exports:m.exports,React:{createElement:node},console:{error(){}},alert(){},window:{confirm:()=>true},
    require(name:string){if(name==='react')return react;if(name==='../components/auth-provider')return {useAuth:()=>({user:{uid:'staff',role,email:'fixture@example.invalid'}})};
      if(name==='../lib/firebase'||name==='firebase/firestore')return firestore;if(helpers[name])return helpers[name];
      if(name==='../lib/auditPage')return {firstAuditCursors:()=>({createdAt:null,timestamp:null})};
      if(name==='lucide-react')return new Proxy({},{get:(_,key)=>String(key)});if(name==='clsx')return {clsx:()=>''};throw Error(name);},
  });
  function visit(v:any):any[]{if(Array.isArray(v))return v.flatMap(visit);return v&&typeof v==='object'?[v,...visit(v.props?.children)]:[];}
  const form=visit(m.exports.Settings()).find(x=>x.type==='form');
  return {records, submit:async()=>{form?.props.onSubmit({preventDefault(){}}); for(let i=0;i<20;i++)await Promise.resolve();},hasForm:!!form};
}

test('role change and audit roll back together when audit is denied',async()=>{
  const h=harness(true);await h.submit();assert.equal(h.records.get('users/target').role,'user');
});
test('valid role change writes audit with authenticated adminUid',async()=>{
  const h=harness();await h.submit();assert.equal(h.records.get('users/target').role,'moderator');
  const audit=[...h.records.entries()].find(([path])=>path.startsWith('audit_logs/'))?.[1];
  assert.equal(audit?.adminUid,'staff');assert.equal(audit?.action,'CHANGE_ROLE');
});
test('viewer and moderator do not get Settings role mutation form',()=>{
  for(const role of ['viewer','moderator','user'])assert.equal(harness(false,role).hasForm,false);
});
