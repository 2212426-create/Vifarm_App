'use strict';
// A positive packaging list. Developer evidence/tests remain in the workspace;
// no application data is changed and no release build is triggered here.
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const root=path.resolve(__dirname, '../..'),output=path.join(root,'.tooling/chrome-acceptance/handover-runtime-manifest.json');
const api=['server.cjs','service.cjs','domain.cjs','outline.cjs','ai.cjs','outbox-policy.cjs','store-registration.cjs','legacy-contracts.cjs','runtime.cjs','local-private-storage.cjs','local-runtime.json','package.json','package-lock.json'];
const entries=[];
function add(relative){
 if(/(^|\/)(test|tests|fixtures?|\.tooling|\.git|node_modules)(\/|$)|\.test\.|\.map$|(^|\/)\.env(?:\.|$)/i.test(relative))throw Error('Development/secret/source-map file cannot enter runtime manifest');
 const absolute=path.join(root,relative),stat=fs.lstatSync(absolute);if(!stat.isFile()||stat.isSymbolicLink())throw Error('Runtime file must be a regular file');
 entries.push({path:relative,size:stat.size,sha256:crypto.createHash('sha256').update(fs.readFileSync(absolute)).digest('hex')});
}
for(const file of api){
 const relative='services/application-api/'+file;add(relative);
 if(file.endsWith('.cjs'))for(const match of fs.readFileSync(path.join(root,relative),'utf8').matchAll(/require\(['"]\.\/([^'"]+)['"]\)/g))if(!api.includes(match[1]))throw Error('Missing local runtime dependency: '+match[1]);
}
// Preserve real operator entrypoints and their local dependencies. Inspection,
// publication, acceptance, browser-control and worker-runner scripts are absent.
for(const relative of ['scripts/ops/start_vifarm_host.ps1','scripts/ops/run_vifarm.ps1','scripts/ops/host_runtime.ps1','scripts/firebase/private_storage_acl.ps1','docs/OPERATIONS.md'])add(relative);
for(const file of ['local-chrome.json','local-android.json','local-android-usb.json']){
 const relative='apps/mobile-flutter/config/'+file;
 const config=JSON.parse(fs.readFileSync(path.join(root,relative),'utf8'));
 const allowed=new Set(['VIFARM_API_URL','ALLOW_LOCAL_API','USE_FIREBASE_EMULATORS']);
 if(Object.keys(config).some(k=>!allowed.has(k))||config.USE_FIREBASE_EMULATORS!=='false')throw Error('Unreviewed mobile connection configuration');
 add(relative);
}
function walk(dir){
 for(const item of fs.readdirSync(path.join(root,dir),{withFileTypes:true})){
  const relative=dir+'/'+item.name;if(item.isSymbolicLink())throw Error('Symlink in build output');
  if(item.isDirectory())walk(relative);else add(relative);
 }
}
walk('apps/admin-web/dist');
const artifact={status:'PARTIAL_HANDOVER_MANIFEST',scope:'Existing Admin production artifact, API runtime, operator launch dependencies and non-secret local connection config',entries,excluded:['Developer workspace .tooling and evidence','Unit/regression/integration tests and fixtures','Environment/credential files','Debug entrypoints and browser tooling','node_modules, SDK/cache, temporary files'],pending:['Flutter release artifact has not been built/accepted; lib/main.dart and development project remain intact','Cleanup is approved but awaits protected host execution and reconciliation; conditional store review held','Dependency installation profile needs final packaging review; explicit data holds remain'],productionWrites:0};
fs.writeFileSync(output,JSON.stringify(artifact,null,2));console.log(JSON.stringify({status:artifact.status,files:entries.length,output,productionWrites:0}));
