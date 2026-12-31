'use strict';
// Canonical moderation audits are committed atomically with the decision.
// They remain immutable; this adapter never writes an audit/event ACK.
// Deliberately NOT registered in the approved notification session runner.
const {requireValue:check,id,digest,active}=require('./domain.cjs');
const decisions={
  APPROVE_VIDEO:['video_approved','approved'],
  APPROVE_AND_PROTECT_VIDEO:['video_approved','approved'],
  REJECT_VIDEO:['video_rejected','rejected'],
  APPEAL_APPROVED:['video_appeal_approved','approved','approved'],
  APPEAL_APPROVED_WITH_EXEMPTION:['video_appeal_approved','approved','approved'],
  APPEAL_REJECTED:['video_appeal_rejected','copyright_restricted','rejected'],
};
function decisionPayload(auditId,audit,video,appeal){
  id(auditId);check(audit&&video,'moderation-source','Decision source does not exist',404);
  check(audit.logId===auditId,'moderation-source','Audit document identity differs');
  const mapping=decisions[audit.action];check(mapping,'moderation-action','Not a notification-producing moderation decision',422);
  const [action,status,appealStatus]=mapping;
  id(audit.actorUid);id(audit.videoId);id(video.authorId);
  check(['admin','moderator'].includes(audit.actorType),'moderation-actor','Staff decision required',403);
  check(Number.isSafeInteger(audit.assetVersion)&&audit.assetVersion>0&&audit.assetVersion===(video.assetVersion??1),
    'moderation-version','Decision belongs to another asset version');
  check(Number.isSafeInteger(audit.createdAtMs)&&audit.createdAtMs>0&&audit.newStatus===status&&
    video.moderationStatus===status&&video.reviewedByUid===audit.actorUid&&video.reviewedAt===audit.createdAtMs&&
    video.status!=='deleted'&&video.isDeleted!==true&&video.isPublic===(status==='approved'),
    'moderation-stale','Stored decision is no longer current');
  if(appealStatus){
    id(audit.appealId);
    check(appeal&&appeal.videoId===audit.videoId&&appeal.authorId===video.authorId&&
      appeal.assetVersion===audit.assetVersion&&appeal.status===appealStatus&&
      appeal.reviewedByUid===audit.actorUid&&appeal.reviewedAtMs===audit.createdAtMs&&
      video.activeAppealId===audit.appealId&&video.appealStatus===appealStatus,
      'moderation-appeal','Appeal identity/version/decision changed');
  }
  const identity={fromUid:audit.actorUid,action,videoId:audit.videoId,assetVersion:audit.assetVersion,
    timestamp:audit.createdAtMs,...(appealStatus?{appealId:audit.appealId}:{})};
  // Two audit copies of the same committed decision must not duplicate a notice.
  const notificationId=`moderation_${digest({recipientUid:video.authorId,...identity})}`;
  return {auditId,recipientUid:video.authorId,notificationId,payload:{...identity,fromUsername:'',isRead:false}};
}
function createModerationNotifications({db,rtdb,now=Date.now}){
  async function prepare(auditId){
    const audit=(await db.doc(`moderation_audit_logs/${id(auditId)}`).get()).data();
    check(audit,'moderation-source','Decision audit does not exist',404);
    const [video,appeal,actor,profile]=await Promise.all([
      db.doc(`videos/${id(audit.videoId)}`).get(),
      audit.appealId?db.doc(`copyright_appeals/${id(audit.appealId)}`).get():null,
      db.doc(`users/${id(audit.actorUid)}`).get(),db.doc(`profiles/${id(audit.actorUid)}`).get(),
    ]);
    check(active(actor.data())&&['admin','moderator'].includes(actor.data().role),'moderation-actor','Actor is not active staff',403);
    const prepared=decisionPayload(auditId,audit,video.data(),appeal?.data());
    const recipient=(await db.doc(`users/${prepared.recipientUid}`).get()).data();
    check(active(recipient),'moderation-recipient','Recipient is unavailable',403);
    prepared.payload.fromUsername=profile.data()?.username??'Quản trị viên';
    return prepared;
  }
  async function deliver(auditId,scope){
    // A separate exact-ID approval is mandatory; the current session approval
    // does not grant this event type and cannot reach this adapter.
    check(scope?.eventType==='moderation'&&Array.isArray(scope.auditIds)&&scope.auditIds.length<=20&&scope.auditIds.includes(auditId)&&
      Array.isArray(scope.notificationIds)&&scope.notificationIds.length<=20&&
      Number.isFinite(scope.notBefore)&&Number.isFinite(scope.expiresAt)&&
      scope.expiresAt>now()&&scope.expiresAt-scope.notBefore<=3600000,
      'moderation-scope','Separate bounded moderation approval required',403);
    const prepared=await prepare(auditId),p=prepared.payload;
    check(scope.actorUids?.includes(p.fromUid)&&scope.recipientUids?.includes(prepared.recipientUid)&&
      p.timestamp>=scope.notBefore&&p.timestamp<=now()&&scope.notificationIds?.includes(prepared.notificationId),
      'moderation-scope','Exact actor/recipient/decision was not approved',403);
    if(scope.dryRun!==false)return {...prepared,dryRun:true,writes:0};
    const ref=rtdb.ref(`Notifications/${prepared.recipientUid}/${prepared.notificationId}`);
    const result=await ref.transaction(old=>{
      check(!old||['fromUid','action','videoId','assetVersion','timestamp','appealId'].every(k=>(old[k]??null)===(p[k]??null)),
        'notification-conflict','Notification key belongs to another decision');
      return old??p;
    });
    check(result.committed&&result.snapshot.exists(),'notification-ack','Notification ACK not verified');
    return {notificationId:prepared.notificationId,recipientUid:prepared.recipientUid,acknowledged:true};
  }
  return {prepare,deliver};
}
module.exports={decisionPayload,createModerationNotifications};
