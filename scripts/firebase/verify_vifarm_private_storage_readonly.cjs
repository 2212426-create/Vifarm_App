'use strict';
// The bearer stays inside the existing Admin tab; no token is returned/logged.
const {read}=require('../../.tooling/chrome-acceptance/integration-runtime-read.cjs');
read('Admin',`(async()=>{
 const {auth}=await import('/src/lib/firebase.ts'),storeId='n0tpxji7SQb6Bq6Lla3LyGAnO9N2';
 if(auth?.currentUser?.uid!=='oDEFLz0xmtSE77uN4FzvoGBdWXu1'||auth.app.options.projectId!=='mytiktokclone-f9789')throw Error('Retained Admin identity mismatch');
 const documentId='missing_'+crypto.randomUUID().replaceAll('-','');
 const response=await fetch('http://127.0.0.1:8081/v1/stores/'+storeId+'/documents/'+documentId,{headers:{Authorization:'Bearer '+await auth.currentUser.getIdToken()},signal:AbortSignal.timeout(5000)});
 const body=await response.json();
 return {status:response.status,code:body.code??null,documentMissing:body.message==='Document unavailable',businessWrites:0};
})()`,'private-storage-missing-document-probe').then(result=>{
 console.log(JSON.stringify(result));
 if(result.status!==404||result.code!=='not-found'||result.documentMissing!==true)process.exitCode=1;
}).catch(error=>{console.error(JSON.stringify({status:'PROBE_BLOCKED',message:error.message,businessWrites:0}));process.exitCode=1});
