// Seed fixtures through the Emulator admin context, then execute real Flutter
// repositories via authenticated Android SDK clients. Never targets production.
const fs=require('node:fs'),path=require('node:path'),{spawnSync}=require('node:child_process');
const {initializeTestEnvironment}=require('@firebase/rules-unit-testing');
const {doc,setDoc}=require('firebase/firestore');
async function main(){
  if(process.env.FIRESTORE_EMULATOR_HOST!=='127.0.0.1:8186'||process.env.FIREBASE_AUTH_EMULATOR_HOST!=='127.0.0.1:9198')throw Error('Dedicated Emulators required');
  const root=path.resolve(__dirname,'../..'), projectId='demo-vifarm-follow';
  // NEVER reuse the real app ID. Flutter test defaults to uninstall-after-test.
  // A separate QA host must depend on this repository's Dart package by path.
  const qaDir=path.join(root,'.dart_tool/follow_qa_host');
  const gradle=path.join(qaDir,'android/app/build.gradle.kts');
  const qaId=fs.existsSync(gradle)?fs.readFileSync(gradle,'utf8').match(/^\s*applicationId\s*=\s*"([^"]+)"/m)?.[1]:null;
  if(qaId!=='com.example.vifarm_follow_qa')
    throw Error('Safety stop: prepare isolated com.example.vifarm_follow_qa host; production app ID is forbidden');
  fs.mkdirSync(path.join(qaDir,'integration_test'),{recursive:true});
  fs.copyFileSync(path.join(root,'integration_test/follow_firestore_test.dart'),path.join(qaDir,'integration_test/follow_firestore_test.dart'));
  const env=await initializeTestEnvironment({projectId,firestore:{host:'127.0.0.1',port:8186,rules:fs.readFileSync(path.join(__dirname,'rules/firestore.follow-hotfix.rules'),'utf8')}});
  try{
    await env.clearFirestore();
    const users={};
    for(const key of ['a','b']){
      const response=await fetch('http://127.0.0.1:9198/identitytoolkit.googleapis.com/v1/accounts:signUp?key=demo-key',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({email:`follow-${key}@emulator.invalid`,password:'Emulator-Only-42!',returnSecureToken:true})});
      const data=await response.json();if(!response.ok)throw Error('Emulator Auth fixture failed');users[key]=data.localId;
    }
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore();
      for(const [key,uid]of Object.entries(users)){
        await setDoc(doc(db,`users/${uid}`),{userId:uid,username:`Emulator ${key}`,status:'active',role:'user',isPrivate:false,following:0,followers:0});
        await setDoc(doc(db,`profiles/${uid}`),{userId:uid,username:`Emulator ${key}`,fullname:`Emulator ${key}`,isPrivate:false});
      }
      for(const [id,change]of Object.entries({'emulator-public':{},'emulator-private':{isPublic:false},'emulator-hidden':{status:'hidden'}}))
        await setDoc(doc(db,`videos/${id}`),{videoId:id,authorId:users.b,username:'Emulator b',videoUri:'https://example.invalid/emulator-only.mp4',isPublic:true,status:'active',moderationStatus:'approved',timestamp:10,...change});
    });
    const device=process.env.FOLLOW_ANDROID_DEVICE;
    if(!device||!/^[A-Za-z0-9_.:-]+$/.test(device))throw Error('Provide connected test device ID');
    const result=spawnSync('cmd.exe',['/d','/s','/c',`flutter test --no-pub --no-uninstall integration_test/follow_firestore_test.dart -d ${device}`],{cwd:qaDir,stdio:'inherit',env:process.env});
    if(result.status!==0)throw Error(`Android SDK integration exit ${result.status}`);
  }finally{await env.cleanup();}
}
main().catch(e=>{console.error(e);process.exitCode=1;});
