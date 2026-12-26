import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import { transformSync } from 'esbuild';

function mount() {
  let actor:any={uid:'staff',role:'admin'}, index=0, effect:any;
  const values:any[]=[], calls:any[]=[];
  const createElement=(type:any,props:any,...children:any[])=>({type,props:{...props,children}});
  const react={useState(initial:any){const i=index++;if(!(i in values))values[i]=initial;
    return [values[i],(next:any)=>values[i]=typeof next==='function'?next(values[i]):next];},
    useEffect(run:any,deps:any[]){if(!effect||deps.some((v,i)=>v!==effect.deps[i])){effect?.cleanup?.();effect={deps,cleanup:run()};}}};
  const module={exports:{} as any};
  vm.runInNewContext(transformSync(fs.readFileSync(new URL('./UserFollowCounts.tsx',import.meta.url),'utf8'),{loader:'tsx',format:'cjs'}).code,{
    module,exports:module.exports,React:{createElement},Promise,
    require(name:string){if(name==='react')return react;if(name==='./auth-provider')return {useAuth:()=>({user:actor})};
      if(name==='../lib/firebase')return {db:{}};
      if(name==='firebase/firestore')return {collection:(_:any,...parts:string[])=>parts.join('/'),documentId:()=>'__name__',
        where:(...args:any[])=>args,query:(path:any,filter:any)=>({path,filter}),getCountFromServer:(q:any)=>new Promise((resolve,reject)=>calls.push({...q,resolve:(count:number)=>resolve({data:()=>({count})}),reject}))};
      throw Error(name);},
  });
  const render=(uid='seller',nextActor=actor)=>{actor=nextActor;index=0;return module.exports.UserFollowCounts({uid});};
  const text=(n:any):string=>Array.isArray(n)?n.map(text).join(' '):n&&typeof n==='object'?text(n.props?.children):String(n??'');
  return {render,text,calls};
}
const settle=()=>new Promise(resolve=>setImmediate(resolve));

test('follow counts use authoritative relation aggregations and exclude legacy dump',async()=>{
  const h=mount();h.render();assert.equal(h.calls.length,2);
  assert.equal(h.calls[0].path,'profiles/seller/followers');assert.deepEqual(Array.from(h.calls[0].filter),['__name__','!=','dump']);
  h.calls[0].resolve(1);h.calls[1].resolve(3);await settle();
  assert.match(h.text(h.render()),/1\s+fl ·\s+3\s+đang theo dõi/);
});
test('failed counts show an error rather than a fabricated zero and retry',async()=>{
  const h=mount();h.render();h.calls[0].reject(Error('permission-denied'));h.calls[1].resolve(0);await settle();
  const node=h.render();assert.match(h.text(node),/Không tải được/);assert.doesNotMatch(h.text(node),/0 fl/);
  node.props.children.flat().find((n:any)=>n?.type==='button').props.onClick();h.render();assert.equal(h.calls.length,4);
});
test('old UID completions cannot replace the new account state; viewer opens no queries',async()=>{
  const h=mount();h.render();h.render('other',{uid:'staff-b',role:'admin'});
  h.calls[0].resolve(999);h.calls[1].resolve(999);await settle();assert.doesNotMatch(h.text(h.render('other')),/999/);
  h.calls[2].resolve(2);h.calls[3].resolve(0);await settle();assert.match(h.text(h.render('other')),/2\s+fl/);
  assert.equal(h.render('other',{uid:'staff-b',role:'viewer'}),null);assert.equal(h.calls.length,4);
});
