'use strict';
const fs=require('node:fs'),path=require('node:path'),crypto=require('node:crypto');
const root=path.resolve(__dirname, '../..'),evidence=path.join(root,'.tooling/chrome-acceptance');
const lockedHash='7c9493cbb0ea857db0d0df40df7813c07bbaf2d566a2e759d8e87dd1849117e4';
function assertRegisteredPaths(paths){
 const sorted=paths.slice().sort();
 if(sorted.length!==68||new Set(sorted).size!==68||crypto.createHash('sha256').update(JSON.stringify(sorted)).digest('hex')!==lockedHash)throw Error('Registered 68-path scope changed; refusing automatic expansion');
}
function scope(){
 const registered=JSON.parse(fs.readFileSync(path.join(evidence,'clean-release-registered-paths.json'),'utf8'));
 const paths=registered.map(r=>r.resource).sort();
 assertRegisteredPaths(paths);
 const oldUsers=['X1jnsQqL03NhM8J5frY1GVOwUNJ2','nXddG0E0wRdufq1XFtzR08Ieyy32'];
 const pair=['n0tpxji7SQb6Bq6Lla3LyGAnO9N2','occwZFk0lCSeTt2EjHOOrG8E4vG2'];
 const products=paths.filter(p=>p.startsWith('products/')).map(p=>p.split('/')[1]);
 const queries=[];
 const add=(collection,field,value,reason,op='==')=>queries.push({collection,field,value,op,reason,limit:101});
 for(const p of paths.filter(p=>p.startsWith('journals/')&&p.split('/').length===2))add('videos','relatedJournalId',p.split('/')[1],'registered journal inbound references');
 for(const id of products)add('quote_requests','productId',id,'registered SKU inbound quote references');
 for(const uid of oldUsers){
  for(const [c,f] of [['stores','ownerId'],['journals','ownerId'],['products','sellerId'],['videos','authorId'],['orders','buyerId'],['orders','sellerId'],['social_events','actorUid'],['social_events','targetUid'],['notification_outbox','actorUid'],['notification_outbox','targetUid']])add(c,f,uid,'registered old account dependencies');
  add('chats','memberIds',uid,'registered old account chat references','array-contains');
 }
 for(const p of paths.filter(p=>p.startsWith('orders/')))add('notification_outbox','orderId',p.split('/')[1],'registered order notification integrity');
 for(const p of paths.filter(p=>p.startsWith('quote_requests/')))add('notification_outbox','quoteId',p.split('/')[1],'registered quote notification integrity');
 for(const p of paths.filter(p=>/^(products|journals|campaigns|chats|users)\/[^/]+$/.test(p)))add('audit_logs','targetId',p.split('/')[1],'registered object audit references');
 const campaign='vifarm_test_campaign_integration_a';
 add('ads','campaignId',campaign,'registered campaign ad dependencies');
 add('analytics_events','campaignId',campaign,'registered campaign event dependencies');
 add('orders','sellerId',pair[1],'bounded seller orders; retain only registered SKU references');
 const rtdb=[...new Set(paths.filter(p=>p.startsWith('RTDB:')).map(p=>p.slice(5)))].map(p=>({path:p,limit:1,exact:true}));
 const room=oldUsers.slice().sort().join('_');
 for(const p of ['Chats/'+room,'ChatMembers/'+room,...[...oldUsers,...pair].map(uid=>'Notifications/'+uid)])rtdb.push({path:p,limit:101,exact:false});
 return {registered,paths,queries,rtdb,oldUsers,pair,products,lockedHash};
}
module.exports={scope,root,evidence,assertRegisteredPaths};
