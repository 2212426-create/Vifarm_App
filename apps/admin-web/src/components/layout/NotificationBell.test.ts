import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

function mount(initialRole: string | null = 'admin') {
  let actor: any = initialRole ? {uid:'staff-a',role:initialRole} : null;
  let stateIndex=0,effectIndex=0,refIndex=0,unsubscribed=0;
  const values:any[]=[], refs:any[]=[], effects:any[]=[], callbacks:any[]=[];
  const node=(type:any,props:any,...children:any[])=>({type,props:{...props,children}});
  const react={
    useState(initial:any){const index=stateIndex++;if(!(index in values))values[index]=initial;return [values[index],(next:any)=>{values[index]=typeof next==='function'?next(values[index]):next;}];},
    useRef(initial:any){const index=refIndex++;return refs[index]??(refs[index]={current:initial});},
    useEffect(run:any,deps:any[]){const index=effectIndex++, old=effects[index];if(!old||deps.some((v,i)=>v!==old.deps[i])){old?.cleanup?.();effects[index]={deps:[...deps],cleanup:run()};}},
  };
  const firebase={db:{},hasFirebaseConfig:true,collection:(_:any,path:string)=>({path}),query:(value:any)=>value,
    orderBy:()=>null,limit:()=>null,onSnapshot:(q:any,next:any,error:any)=>{callbacks.push({path:q.path,next,error});return ()=>{unsubscribed++;};}};
  const module={exports:{} as any};
  vm.runInNewContext(transformSync(fs.readFileSync(new URL('./NotificationBell.tsx',import.meta.url),'utf8'),{loader:'tsx',format:'cjs'}).code,{
    module,exports:module.exports,React:{createElement:node},Date,console,
    document:{addEventListener(){},removeEventListener(){}},
    require(name:string){if(name==='react')return react;if(name==='../../lib/firebase')return firebase;
      if(name==='../auth-provider')return {useAuth:()=>({user:actor,authMode:'firebase',localToken:null})};
      if(name==='../../lib/utils')return {formatTimeAgo:()=>''};if(name==='clsx')return {clsx:()=>''};
      if(name==='lucide-react')return new Proxy({},{get:(_,key)=>String(key)});
      if(name==='../../lib/copyrightCoordinator')return {};throw Error(name);},
  });
  function render(nextActor:any=actor){actor=nextActor;stateIndex=effectIndex=refIndex=0;return module.exports.NotificationBell();}
  function nodes(value:any):any[]{if(Array.isArray(value))return value.flatMap(nodes);return value&&typeof value==='object'?[value,...nodes(value.props?.children)]:[];}
  function text(value:any):string{if(Array.isArray(value))return value.map(text).join(' ');return value&&typeof value==='object'?text(value.props?.children):String(value??'');}
  render();
  return {render,callbacks,values,nodes,text,get unsubscribed(){return unsubscribed;}};
}
const pendingReport={forEach:(visit:any)=>visit({id:'r',data:()=>({status:'pending',reason:'fixture',timestamp:1})})};

test('viewer and logged-out users never subscribe to privileged notification collections',()=>{
  for(const role of ['viewer',null]){const h=mount(role);assert.equal(h.callbacks.length,0);assert.equal(h.render(),null);}
});
test('UID change cancels old notification feeds, clears state and ignores late callbacks',()=>{
  const h=mount();assert.equal(h.callbacks.length,4);const old=h.callbacks[0];old.next(pendingReport);
  assert.equal(h.values[0].length,1);
  h.render({uid:'staff-b',role:'admin'});assert.equal(h.unsubscribed,4);assert.equal(h.values[0].length,0);
  old.next(pendingReport);assert.equal(h.values[0].length,0);
  h.render({uid:'staff-b',role:'viewer'});assert.equal(h.unsubscribed,8);assert.equal(h.render(),null);
});
test('fatal feed errors are visible and retry disposes the failed subscriptions',()=>{
  const h=mount();assert.equal(typeof h.callbacks[0].error,'function');
  h.callbacks[0].error(Error('permission-denied'));
  const closed=h.render();h.nodes(closed).find(n=>n.type==='button').props.onClick();
  const open=h.render();assert.match(h.text(open),/Không tải được thông báo/);
  h.nodes(open).find(n=>n.type==='button'&&h.text(n.props.children).includes('Thử lại')).props.onClick();
  h.render();assert.equal(h.unsubscribed,4);assert.equal(h.callbacks.length,8);
});
