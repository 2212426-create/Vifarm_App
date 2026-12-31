'use strict';
// Firestore read RPCs use the same bounded HTTP/ADC transport as project checks.
// No writer, transaction, commit or batchWrite endpoint exists in this adapter.
function decode(value) {
  if ('nullValue' in value) return null;
  if ('stringValue' in value) return value.stringValue;
  if ('booleanValue' in value) return value.booleanValue;
  if ('integerValue' in value) return Number(value.integerValue);
  if ('doubleValue' in value) return value.doubleValue;
  if ('timestampValue' in value) return { toMillis: () => Date.parse(value.timestampValue) };
  if ('referenceValue' in value) return { path: value.referenceValue, get: true };
  if ('bytesValue' in value) return Buffer.from(value.bytesValue, 'base64');
  if ('geoPointValue' in value) return value.geoPointValue;
  if ('arrayValue' in value) return (value.arrayValue.values ?? []).map(decode);
  if ('mapValue' in value) return decodeFields(value.mapValue.fields ?? {});
  return undefined;
}
const decodeFields = fields => Object.fromEntries(Object.entries(fields).map(([key,value]) => [key,decode(value)]));
function createReadOnlyFirestore(project,request) {
  const root=`https://firestore.googleapis.com/v1/projects/${project}/databases/(default)/documents`;
  const encode = key => key.split('/').map(encodeURIComponent).join('/');
  function document(relative, data) {
    const id=relative.split('/').at(-1);
    return {id,exists:!!data, data:()=>data ? decodeFields(data.fields ?? {}) : undefined, ref:{collection:child=>collection(`${relative}/${child}`)}};
  }
  function collection(relative) {
    const segments=relative.split('/'), id=segments.pop(), parent=segments.length?'/'+encode(segments.join('/')):'';
    return {
      id,
      limit:limit=>({get:async()=>{
        const response=await request(`${root}/${encode(relative)}?pageSize=${limit}&orderBy=__name__`);
        const docs=(response.documents??[]).map(d=>document(`${relative}/${decodeURIComponent(d.name.split('/').at(-1))}`,d));
        return {size:docs.length,docs};
      }}),
      count:()=>({get:async()=>{
        const response=await request(`${root}${parent}:runAggregationQuery`,{structuredAggregationQuery:{structuredQuery:{from:[{collectionId:id}]},aggregations:[{alias:'count',count:{}}]}});
        const value=response.find(r=>r.result?.aggregateFields?.count)?.result.aggregateFields.count;
        if(!value)throw Error('Missing count response');
        return {data:()=>({count:Number(value.integerValue)})};
      }})
    };
  }
  return {collection,doc:relative=>({get:async()=>{
    try{return document(relative,await request(`${root}/${encode(relative)}`));}
    catch(e){if(e.status===404)return document(relative,null);throw e;}
  }}),listCollections:async()=>{
    const names=[];let pageToken;
    do {const response=await request(`${root}:listCollectionIds`,{pageSize:100,...(pageToken?{pageToken}:{})});names.push(...response.collectionIds??[]);pageToken=response.nextPageToken;}while(pageToken);
    return names.map(id=>({id}));
  },terminate:async()=>{}};
}
module.exports={createReadOnlyFirestore,decodeFields};
