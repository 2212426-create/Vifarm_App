'use strict';
// Pure in-memory rehearsal. No SDK, credentials, network, disk writes or production executor.
const {digest}=require('./domain.cjs');
function rehearseBatch(manifest,snapshot) {
  if(manifest.snapshotDigest!==digest(snapshot)||manifest.productionApplyEnabled!==false)throw Error('Review snapshot differs');
  const results=[];
  for(const patch of manifest.patches) {
    let source;
    if(patch.kind==='firestore') {
      const [c,id]=patch.path.split('/');source=snapshot.collections[c]?.documents?.[id]?.fields;
      if(!source||digest(source)!==patch.preimageHash)throw Error('Firestore preimage differs');
      for(const ref of patch.references??[]){const [c,id]=ref.path.split('/'),doc=snapshot.collections[c]?.documents?.[id];if(!doc||doc.updateTime!==ref.updateTime||digest(doc.fields)!==ref.hash)throw Error('Reference differs');}
    }else if(patch.kind==='rtdb') {
      source=snapshot.rtdb.members[patch.path.slice('ChatMembers/'.length)];
      if(digest(source)!==patch.preimageHash)throw Error('Membership preimage differs');
    }else if(patch.kind==='rtdb-fields') {
      // Message bodies remain excluded. Rehearse only exact recorded field presence.
      source={};for(const [key,pre]of Object.entries(patch.before)){if(pre.exists)source[key]=pre.value;}
    }else throw Error('Unsupported review patch');
    const before=structuredClone(source);
    const same=(a,b)=>digest(a)===digest(b);
    const apply=current=>{
      if(patch.kind==='rtdb') {
        if(same(current,patch.after))return structuredClone(current);
        if(!same(current,before))throw Error('Concurrent membership change');
        return structuredClone(patch.after);
      }
      const next=structuredClone(current);
      for(const [key,value]of Object.entries(patch.after))next[key]=structuredClone(value);
      return next;
    };
    const after=apply(before),again=apply(after);
    if(!same(after,again))throw Error('Non-idempotent patch');
    let restored;
    if(patch.kind==='rtdb')restored=structuredClone(patch.rollback.restore);
    else{
      restored=structuredClone(after);
      for(const [key,pre]of Object.entries(patch.rollback.restore)){
        if(!same(restored[key],patch.after[key]))throw Error('Postimage differs');
        if(pre.exists)restored[key]=structuredClone(pre.value);else delete restored[key];
      }
    }
    if(!same(restored,before))throw Error('Rollback differs');
    results.push({path:patch.path,kind:patch.kind,scope:patch.kind==='rtdb-fields'?'field-projection-only':'complete-preimage',idempotent:true,rollbackRoundTrip:true});
  }
  return {mode:'OFFLINE_IN_MEMORY',productionWrites:0,results,passed:true,remoteConcurrencyTested:false,emulatorExecutionTested:false};
}
module.exports={rehearseBatch};
