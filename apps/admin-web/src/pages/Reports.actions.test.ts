import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

function harness({failVideo=false,failAudit=false,status='pending',role='admin'}={}) {
  const report={id:'r',reporterId:'reporter',targetType:'video',targetId:'v',reason:'Fixture',details:'',appeal:'',status:'pending',createdAt:1,handledBy:''};
  const records=new Map<string,Record<string,unknown>>([['reports/r',{...report,status}],['videos/v',{moderationStatus:'approved',isPublic:true}]]);
  let index=0;
  const node=(type:unknown,props:Record<string,unknown>,...children:unknown[])=>({type,props:{...props,children}});
  const react={useState(value:unknown){const position=index++;return [position===0?[report]:position===1?false:value,()=>{}];},useEffect(){},useMemo:(callback:()=>unknown)=>callback()};
  const ref=(_db:unknown,collection:string,id:string)=>({path:`${collection}/${id}`});
  const updateDoc=async (ref:{path:string},data:Record<string,unknown>)=>{
    if(failVideo&&ref.path.startsWith('videos/'))throw Error('isolated denied video write');
    records.set(ref.path,{...records.get(ref.path),...data});
  };
  const runTransaction=async (_db:unknown,callback:(tx:unknown)=>Promise<void>)=>{
    const pending:Array<[{path:string},Record<string,unknown>]>=[];
    await callback({get:async (ref:{path:string})=>({exists:()=>records.has(ref.path),data:()=>records.get(ref.path)}),update:(ref:{path:string},data:Record<string,unknown>)=>{
      if(failVideo&&ref.path.startsWith('videos/'))throw Error('isolated denied video write');
        pending.push([ref,data]);
    },set:(ref:{path:string},data:Record<string,unknown>)=>{
      if(failAudit)throw Error('isolated denied audit write');
      pending.push([ref,data]);
    }});
    for(const [ref,data]of pending)records.set(ref.path,{...records.get(ref.path),...data});
  };
  const firestore={db:{},doc:ref,updateDoc,runTransaction};
  let actions={};
  const helper=new URL('../lib/reportActions.ts',import.meta.url);
  if(fs.existsSync(helper)) {
    const helperModule={exports:{}};
    vm.runInNewContext(transformSync(fs.readFileSync(helper,'utf8'),{loader:'ts',format:'cjs'}).code,{module:helperModule,exports:helperModule.exports,require(){throw Error('Runtime IO must stay in the component boundary');},Error});
    actions=helperModule.exports;
  }
  const module={exports:{} as {Reports:()=>unknown}};
  const code=transformSync(fs.readFileSync(new URL('./Reports.tsx',import.meta.url),'utf8'),{loader:'tsx',format:'cjs'}).code;
  vm.runInNewContext(code,{module,exports:module.exports,React:{createElement:node},console:{error(){}},alert(){},require(name:string){
    if(name==='react')return react;
    if(name==='../components/auth-provider')return {useAuth:()=>({user:{uid:'staff',email:'fixture@example.invalid',role}})};
    if(name==='../lib/firebase'||name==='firebase/firestore')return firestore;
    if(name==='../lib/utils')return {formatTimeAgo:()=>''};
    if(name==='lucide-react')return new Proxy({},{get:(_,key)=>String(key)});
    if(name==='clsx')return {clsx:()=>''};
    if(name==='../lib/reportActions')return actions;
    throw Error(`Unexpected dependency ${name}`);
  }});
  const tree=module.exports.Reports();
  function visit(value:any):Array<any>{if(Array.isArray(value))return value.flatMap(visit);if(!value||typeof value!=='object')return [];return [value,...visit(value.props?.children)];}
  const buttons=visit(tree).filter(value=>value.type==='button'&&typeof value.props.onClick==='function'&&visit(value.props.children).some(child=>child.type==='CheckCircle'));
  return {records,resolve:buttons[0]?.props.onClick};
}

test('failed video moderation cannot leave its report resolved',async()=>{
  const h=harness({failVideo:true});await h.resolve();
  assert.equal(h.records.get('reports/r')!.status,'pending');
  assert.equal(h.records.get('videos/v')!.moderationStatus,'approved');
});
test('failed audit cannot commit report or video moderation',async()=>{
  const h=harness({failAudit:true});await h.resolve();
  assert.equal(h.records.get('reports/r')!.status,'pending');
  assert.equal(h.records.get('videos/v')!.moderationStatus,'approved');
  assert.equal(h.records.has('audit_logs/report_r'),false);
});
test('stale pending row cannot overwrite a report already handled by another staff member',async()=>{
  const h=harness({status:'dismissed'});await h.resolve();
  assert.equal(h.records.get('reports/r')!.status,'dismissed');
  assert.equal(h.records.get('videos/v')!.moderationStatus,'approved');
});
test('valid report resolution updates report and video together',async()=>{
  const h=harness();await h.resolve();
  assert.equal(h.records.get('reports/r')!.status,'resolved');
  assert.equal(h.records.get('videos/v')!.moderationStatus,'rejected');
  assert.equal(h.records.get('videos/v')!.isPublic,false);
  assert.equal(h.records.get('audit_logs/report_r')!.adminUid,'staff');
});
test('viewer and ordinary user have no report write controls',()=>{
  for(const role of ['viewer','user'])assert.equal(harness({role}).resolve,undefined);
});
