'use strict';
const {test}=require('node:test'),assert=require('node:assert/strict');
const {decisionPayload,createModerationNotifications}=require('../src/moderation-notifications.cjs');
const audit={logId:'decision',videoId:'video',actorUid:'staff',actorType:'moderator',assetVersion:2,
  action:'APPROVE_VIDEO',newStatus:'approved',createdAtMs:1000};
const video={authorId:'owner',assetVersion:2,status:'active',moderationStatus:'approved',isPublic:true,
  reviewedByUid:'staff',reviewedAt:1000};
test('canonical committed decision preserves actor, owner, asset and stable idempotency key',()=>{
  const p=decisionPayload('decision',audit,video);
  assert.equal(p.recipientUid,'owner');assert.equal(p.payload.fromUid,'staff');
  assert.equal(p.payload.assetVersion,2);assert.equal(p.payload.videoId,'video');
  assert.equal(p.payload.action,'video_approved');
  assert.equal(p.notificationId,decisionPayload('copy',{...audit,logId:'copy'},video).notificationId);
});
test('stale version, mismatching status/actor/time and wrong audit identity are rejected',()=>{
  for(const change of [{assetVersion:3},{moderationStatus:'pending_review'},{reviewedByUid:'other'},{reviewedAt:999},{isPublic:false}])
    assert.throws(()=>decisionPayload('decision',audit,{...video,...change}));
  assert.throws(()=>decisionPayload('other',audit,video));
});
test('appeal notification requires matching owner, asset version and reviewed appeal',()=>{
  const a={...audit,action:'APPEAL_APPROVED',appealId:'appeal'};
  const v={...video,activeAppealId:'appeal',appealStatus:'approved'};
  const p={videoId:'video',authorId:'owner',assetVersion:2,status:'approved',reviewedByUid:'staff',reviewedAtMs:1000};
  assert.equal(decisionPayload('decision',a,v,p).payload.action,'video_appeal_approved');
  assert.throws(()=>decisionPayload('decision',a,v,{...p,assetVersion:1}));
  assert.throws(()=>decisionPayload('decision',a,v,{...p,authorId:'other'}));
});
test('separate approval is required; dry run and acknowledged repeat preserve audit and read state',async()=>{
  const records={'moderation_audit_logs/decision':audit,'videos/video':video,
    'users/staff':{role:'moderator',status:'active'},'profiles/staff':{username:'staff'},'users/owner':{status:'active'}};
  const values=new Map();const db={doc:path=>({get:async()=>({data:()=>records[path]})})};
  const rtdb={ref:path=>({transaction:async fn=>{
    const next=fn(values.get(path));values.set(path,next);
    return {committed:true,snapshot:{exists:()=>true}};
  }})};
  const service=createModerationNotifications({db,rtdb,now:()=>1500});
  await assert.rejects(service.deliver('decision',{selection:[{collection:'social_events',id:'decision'}]}));
  const prepared=await service.prepare('decision');
  const scope={eventType:'moderation',auditIds:['decision'],notificationIds:[prepared.notificationId],
    actorUids:['staff'],recipientUids:['owner'],notBefore:1000,expiresAt:2000};
  assert.equal((await service.deliver('decision',scope)).writes,0);assert.equal(values.size,0);
  await service.deliver('decision',{...scope,dryRun:false});
  const key=`Notifications/owner/${prepared.notificationId}`;values.get(key).isRead=true;
  await service.deliver('decision',{...scope,dryRun:false});
  assert.equal(values.size,1);assert.equal(values.get(key).isRead,true);
  assert.deepEqual(records['moderation_audit_logs/decision'],audit);
});
