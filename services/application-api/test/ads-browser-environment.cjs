'use strict';
// Disposable real-source clients and real Firebase Emulators. Never production.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path'),http=require('node:http');
const root=path.resolve(__dirname,'../../..'),out=path.join(root,'.tooling/ads-audit');
const projectId='demo-vifarm-recovery';
async function main(){
 assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8187');
 assert.equal(process.env.FIREBASE_AUTH_EMULATOR_HOST,'127.0.0.1:9097');
 assert.equal(process.env.FIREBASE_DATABASE_EMULATOR_HOST,'127.0.0.1:9007');
 assert.equal(process.env.GCLOUD_PROJECT,projectId);assert.ok(!process.env.GOOGLE_APPLICATION_CREDENTIALS);
 const {initializeApp}=require('firebase-admin/app'),{getFirestore,FieldValue}=require('firebase-admin/firestore'),{getAuth}=require('firebase-admin/auth'),{getDatabase}=require('firebase-admin/database');
 const app=initializeApp({projectId,databaseURL:`http://127.0.0.1:9007/?ns=${projectId}-default-rtdb`},'ads-browser-isolated');
 const db=getFirestore(app),auth=getAuth(app),rtdb=getDatabase(app);
 for(const role of ['admin','buyer','author']){
   const uid='ads_'+role;try{await auth.getUser(uid)}catch(e){if(e.code!=='auth/user-not-found')throw e;await auth.createUser({uid,email:`ads-${role}@emulator.invalid`,password:'emulator-only-password',emailVerified:true})}
   await db.doc('users/'+uid).set({userId:uid,username:uid,role:role==='admin'?'admin':'user',status:'active',lifecycleState:'active',isPrivate:false,createdAt:Date.now()});
   await db.doc('profiles/'+uid).set({userId:uid,username:uid,fullname:'Isolated '+role,usernameKey:uid,likes:0,followers:0,following:0,isPrivate:false});
 }
 for(let i=1;i<=7;i++)await db.doc('videos/ads_video_'+i).set({videoId:'ads_video_'+i,authorId:'ads_author',username:'ads_author',isPublic:true,status:'active',mediaState:'ready',moderationStatus:'approved',videoUri:'https://media.vifarm-qa.test/ordinary.webm',thumbnailUri:'',description:'Isolated agricultural video '+i,hashtags:['dalat'],region:'Lâm Đồng',totalLikes:0,totalComments:0,watchCount:0,timestamp:Date.now()+i});
 await db.doc('profiles/ads_buyer/following/ads_author').set({userId:'ads_author'});
 await rtdb.ref('security_controls').set({chatMembershipReady:true,chatSecurityEpoch:'ads-isolated'});
 const base=require('../src/service.cjs').createService({db,rtdb,auth,FieldValue,log:()=>{}});
 const outline=require('../src/outline.cjs').createOutlineService({db,rtdb,FieldValue,analyze:async()=>{throw Error('Not part of ad QA')}});
 const api=require('../src/server.cjs').createApp({auth,service:{...base,...outline},identity:{qaOnly:true,projectId,outboxEnabled:false,sourceRevision:require('../src/runtime.cjs').revision(),runtimeId:'ads-isolated'},allowDynamicLocalhost:true,log:()=>{}});
 const apiServer=api.listen(0,'127.0.0.1');await new Promise(r=>apiServer.once('listening',r));
 const apiBase='http://127.0.0.1:'+apiServer.address().port;
 Object.assign(process.env,{VITE_FIREBASE_API_KEY:'demo-emulator-key',VITE_FIREBASE_PROJECT_ID:projectId,VITE_FIREBASE_AUTH_DOMAIN:'localhost',VITE_FIREBASE_APP_ID:'1:1234567890:web:adsaudit',VITE_FIREBASE_MESSAGING_SENDER_ID:'1234567890',VITE_FIREBASE_DATABASE_URL:`http://127.0.0.1:9007/?ns=${projectId}-default-rtdb`,VITE_USE_FIREBASE_EMULATORS:'true',VITE_ENABLE_LOCAL_DEMO:'false',VITE_VIFARM_API_URL:apiBase});
 const free=http.createServer();await new Promise(r=>free.listen(0,'127.0.0.1',r));const adminPort=free.address().port;await new Promise(r=>free.close(r));
 const {createServer}=await import(require('node:url').pathToFileURL(path.join(root,'apps/admin-web/node_modules/vite/dist/node/index.js')).href);
 const vite=await createServer({root:path.join(root,'apps/admin-web'),configLoader:'runner',server:{host:'127.0.0.1',port:adminPort,strictPort:true}});await vite.listen();
 const flutterRoot=path.join(out,'flutter');
 const types={'.html':'text/html','.js':'application/javascript','.json':'application/json','.wasm':'application/wasm','.png':'image/png','.woff2':'font/woff2','.ttf':'font/ttf','.css':'text/css','.svg':'image/svg+xml'};
 const flutterServer=http.createServer((req,res)=>{
   const relative=decodeURIComponent(new URL(req.url,'http://localhost').pathname),file=path.resolve(flutterRoot,'.'+(relative==='/'?'/index.html':relative));
   if(!file.startsWith(flutterRoot+path.sep)||!fs.existsSync(file)||!fs.statSync(file).isFile()){res.writeHead(404);res.end();return}
   res.writeHead(200,{'Content-Type':types[path.extname(file)]||'application/octet-stream','Cache-Control':'no-store'});fs.createReadStream(file).pipe(res);
 });await new Promise(r=>flutterServer.listen(0,'127.0.0.1',r));
 const state={projectId,apiBase,adminBase:'http://127.0.0.1:'+adminPort,flutterBase:'http://127.0.0.1:'+flutterServer.address().port,productionWrites:0};fs.writeFileSync(path.join(out,'runtime.json'),JSON.stringify(state,null,2));console.log('ADS_QA_READY',JSON.stringify(state));
 const stop=async()=>{await vite.close();flutterServer.close();apiServer.close();await app.delete();process.exit(0)};process.on('SIGINT',stop);process.on('SIGTERM',stop);
}
main().catch(e=>{console.error(e);process.exitCode=1});
