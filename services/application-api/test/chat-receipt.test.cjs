const {test}=require('node:test');
const assert=require('node:assert/strict');
const {createService}=require('../src/service.cjs');
const {createApp}=require('../src/server.cjs');
function fixture(){
 const rows={security_controls:{chatMembershipReady:true,chatSecurityEpoch:2},'ChatMembers/alice_bob':{first:'alice',second:'bob',verified:true,schemaVersion:2,active:true,securityEpoch:2,expiresAtMs:2000},'Chats/alice_bob/m':{senderId:'alice',receiverId:'bob',message:'Fixture',type:'text'}};
 const users={alice:{status:'active'},bob:{status:'active'},other:{status:'active'}};
 for(const uid of ['alice','bob'])rows['account_access/'+uid]={allowed:true,securityEpoch:2,sequence:1,issuedAtMs:500,expiresAtMs:2000,tokensValidAfterSec:0};
 const reads=[];
 const service=createService({db:{doc:path=>({get:async()=>({data:()=>users[path.split('/')[1]]})})},rtdb:{ref:path=>({get:async()=>{reads.push(path);return {val:()=>rows[path]??null};}})},auth:{getUser:async()=>({disabled:false,tokensValidAfterTime:new Date(0).toISOString()})},now:()=>1000});
 return {service,rows,users,reads,input:{peerId:'bob',messageId:'m',payload:{message:'Fixture',type:'text',metadata:null}}};
}
test('receipt uses canonical committed payload and performs no writes',async()=>{
 const f=fixture();assert.deepEqual(await f.service.chatReceipt('alice',{auth_time:1},f.input),{committed:true,matches:true});
 f.input.payload.message='Changed';assert.deepEqual(await f.service.chatReceipt('alice',{auth_time:1},f.input),{committed:true,matches:false});
 delete f.rows['Chats/alice_bob/m'];assert.deepEqual(await f.service.chatReceipt('alice',{auth_time:1},f.input),{committed:false});
});
test('receipt rejects outsiders, revoked session, inactive peer and expired membership before message read',async()=>{
 for(const scenario of ['outsider','session','banned','expired','id','lease']){
  const f=fixture();let uid='alice',token={auth_time:1};
  if(scenario==='outsider')uid='other';if(scenario==='session')token.auth_time=-1;
  if(scenario==='banned')f.users.bob.status='banned';if(scenario==='expired')f.rows['ChatMembers/alice_bob'].expiresAtMs=999;
  if(scenario==='id')f.input.messageId='../outside';
  if(scenario==='lease')f.rows['account_access/alice'].allowed=false;
  await assert.rejects(()=>f.service.chatReceipt(uid,token,f.input));
  assert.ok(!f.reads.some(path=>path.startsWith('Chats/')));
 }
});
test('HTTP receipt route requires Auth and uses authenticated sender rather than body claims',async(t)=>{
 const f=fixture();
 const app=createApp({service:f.service,auth:{verifyIdToken:async token=>({uid:token==='outsider'?'other':'alice',auth_time:1})},log:()=>{}});
 const server=app.listen(0,'127.0.0.1');await new Promise(resolve=>server.once('listening',resolve));
 t.after(()=>new Promise(resolve=>server.close(resolve)));
 const url=`http://127.0.0.1:${server.address().port}/v1/chat/message-receipt`;
 const call=token=>fetch(url,{method:'POST',headers:{'Content-Type':'application/json',...(token?{Authorization:`Bearer ${token}`}:{})},body:JSON.stringify({...f.input,senderId:'forged-body-uid'})});
 assert.equal((await call()).status,401);
 const own=await call('synthetic');assert.equal(own.status,200);assert.deepEqual(await own.json(),{committed:true,matches:true});
 assert.equal((await call('outsider')).status,403);
});


test('chat access preflight distinguishes legacy membership and identity conflict without writes', async () => {
 const f=fixture();const before=structuredClone(f.rows);
 assert.equal((await f.service.chatAccessState('alice','bob')).blockedCode,null);
 assert.deepEqual(f.rows,before);
 delete f.rows['ChatMembers/alice_bob'].verified;
 assert.equal((await f.service.chatAccessState('alice','bob')).blockedCode,'legacy-membership');
 f.rows['ChatMembers/alice_bob'].first='other';
 const state=await f.service.chatAccessState('alice','bob');
 assert.equal(state.blockedCode,'membership-conflict');assert.equal(Object.hasOwn(state,'first'),false);
});
