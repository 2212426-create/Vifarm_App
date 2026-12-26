'use strict';
// Preserve Firestore REST value types without persisting embedded credentials.
const secretField=/(password|passwd|credential|access.?token|refresh.?token|id.?token|private.?key|secret|fcm.?token|device.?token)/i;
function privateDocument(raw, messageMetadataOnly=false) {
  let excluded=false;
  function fields(input) {
    return Object.fromEntries(Object.entries(input??{}).filter(([key])=>{
      if(secretField.test(key)){excluded=true;return false;}return true;
    }).map(([key,v])=>[key,value(v)]));
  }
  function value(v) {
    if(v?.mapValue)return {...v,mapValue:{...v.mapValue,fields:fields(v.mapValue.fields)}};
    if(v?.arrayValue)return {...v,arrayValue:{...v.arrayValue,values:(v.arrayValue.values??[]).map(value)}};
    return v;
  }
  const result={...raw,fields:fields(raw.fields)};delete result.name;
  if(messageMetadataOnly){
    result.fields=Object.fromEntries(['senderId','receiverId','type','timestamp','seenBy','memberIds','createdBy','ownerId','ownershipRevision','isGroup','closed'].filter(k=>result.fields[k]!==undefined).map(k=>[k,result.fields[k]]));
    result.contentExcluded=true;
  }
  if(excluded)result.secretFieldsExcluded=true;
  return result;
}
module.exports={privateDocument};
