'use strict';
// New bounded contract scenarios, using a fresh demo namespace on existing emulators.
// No Auth accounts are created, no database is reset, and no production host is used.
const fs=require('node:fs'),path=require('node:path'),assert=require('node:assert/strict');
const {randomUUID}=require('node:crypto');
const {initializeTestEnvironment,assertFails,assertSucceeds}=require('@firebase/rules-unit-testing');
const firebase=require('firebase/compat/app').default;
require('firebase/compat/firestore');require('firebase/compat/database');
const {createService}=require('../src/service.cjs');
const {createOutlineService}=require('../src/outline.cjs');
const root=path.resolve(__dirname,'../../..'),rows=[];
const pass=name=>{rows.push({name,result:'PASS'});console.log('PASS',name);};
async function main(){
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8217');
  assert.equal(process.env.FIREBASE_DATABASE_EMULATOR_HOST,'127.0.0.1:9037');
  assert.ok(!process.env.GOOGLE_APPLICATION_CREDENTIALS&&!process.env.VIFARM_STORE_DOCUMENT_BUCKET);
  const projectId='demo-vf-next-'+randomUUID().slice(0,10);
  const env=await initializeTestEnvironment({projectId,
    firestore:{host:'127.0.0.1',port:8217,rules:fs.readFileSync(path.join(root,'firebase/firestore.rules'),'utf8')},
    database:{host:'127.0.0.1',port:9037,rules:fs.readFileSync(path.join(root,'firebase/database.rules.json'),'utf8')},
  });
  let complete=false;
  try{
    const client=uid=>env.authenticatedContext(uid,{auth_time:Math.floor(Date.now()/1000)});
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore(),rt=ctx.database();
      const roles={buyer:'user',sellerA:'user',sellerB:'user',outsider:'user',admin:'admin',mod:'moderator',viewer:'viewer',disabledTarget:'user'};
      for(const [uid,role] of Object.entries(roles)){
        await db.doc('users/'+uid).set({userId:uid,role,status:uid==='disabledTarget'?'banned':'active'});
        await db.doc('profiles/'+uid).set({userId:uid,username:uid,followers:0,following:0,likes:0,isPrivate:false});
      }
      const shipping=address=>({methods:[{id:'farm_pickup',name:'QA pickup',fee:0}],pickupAddress:address,provinces:[],conditions:'QA only',preparationTime:'QA',revision:1});
      for(const [seller,suffix] of [['sellerA','A'],['sellerB','B']]){
        await db.doc('stores/store'+suffix).set({ownerId:seller,status:'approved',operatingStatus:'active',storeName:'[QA] Store '+suffix,version:1,shippingConfiguration:shipping('QA pickup '+suffix)});
        await db.doc('products/product'+suffix).set({id:'product'+suffix,sellerId:seller,storeId:'store'+suffix,name:'[QA] product '+suffix,unit:'kg',status:'active',moderationStatus:'approved',saleType:'fixed_price',listedPrice:10000,stock:5,minOrderQuantity:1,quantityStep:1,isDecimalAllowed:false,variants:[],createdAt:1,images:[]});
      }
      await assertFails(client('buyer').firestore().doc('users/buyer').update({role:'admin'}));
      await assertFails(client('buyer').firestore().doc('products/productA').update({stock:999}));
      await assertFails(client('viewer').firestore().doc('products/productA').update({moderationStatus:'rejected'}));
      await assertSucceeds(client('sellerA').firestore().doc('products/productA').update({stock:6}));
      pass('Product owner can update stock; buyer/Viewer cannot; ordinary user cannot grant a role');

      const auth={getUser:async()=>({disabled:false,tokensValidAfterTime:new Date(0).toISOString()})};
      const options={db,rtdb:rt,auth,FieldValue:firebase.firestore.FieldValue,log:()=>{}};
      const service=createService(options),outline=createOutlineService(options);
      for(const uid of ['admin','mod','viewer'])await outline.staff(uid);
      await outline.staff('admin',true);await outline.staff('mod',true);
      await assert.rejects(()=>outline.staff('viewer',true),e=>e.code==='forbidden');
      await assert.rejects(()=>outline.staff('buyer'),e=>e.code==='forbidden');
      const campaign={name:'[QA] paused campaign',status:'paused',startsAt:Date.now()-1000,endsAt:Date.now()+60000,weight:1,regions:['QA'],hashtags:[]};
      await assert.rejects(()=>outline.saveCampaign('viewer','qa_campaign',campaign),e=>e.code==='forbidden');
      await assert.rejects(()=>outline.saveCampaign('mod','qa_campaign',campaign),e=>e.code==='forbidden');
      await outline.saveCampaign('admin','qa_campaign',campaign);
      assert.equal((await outline.adminCampaigns('viewer')).campaigns.length,1);
      assert.equal((await outline.campaigns()).campaigns.length,0);
      pass('Admin/Moderator/Viewer matrix; only Admin writes campaigns and paused campaign stays out of public results');
      const edits=await Promise.allSettled(['First','Second'].map(name=>outline.saveCampaign('admin','qa_campaign',{...campaign,name,expectedRevision:1})));
      assert.equal(edits.filter(row=>row.status==='fulfilled').length,1);
      assert.equal(edits.filter(row=>row.status==='rejected'&&row.reason.code==='campaign-changed').length,1);
      assert.equal((await db.doc('campaigns/qa_campaign').get()).data().revision,2);
      const audit=await db.collection('audit_logs').where('action','==','SAVE_CAMPAIGN').get();
      assert.equal(audit.size,2);
      pass('Real campaign transaction contention accepts one revision update and preserves both immutable audit records');

      const input={requestId:'multi_store',items:[{productId:'productA',variantId:null,quantity:2},{productId:'productB',variantId:null,quantity:1}],shippingMethods:{sellerA:'farm_pickup',sellerB:'farm_pickup'},contactPhone:'0900000000',deliveryAddress:''};
      await db.doc('carts/buyer').set({userId:'buyer',items:input.items});
      const preview=await service.previewCheckout('buyer',input);
      assert.equal((await db.collection('orders').get()).size,0);
      assert.equal((await db.doc('products/productA').get()).data().stock,6);
      await db.doc('stores/storeA').update({shippingConfiguration:shipping('QA changed pickup A')});
      await assert.rejects(()=>service.checkout('buyer',{...input,checkoutQuoteId:preview.checkoutQuoteId}),e=>e.code==='checkout-quote-changed');
      assert.equal((await db.collection('notification_outbox').get()).size,0);
      pass('Changed pickup terms invalidate a multi-store preview without stock, order or notification writes');
      const refreshed=await service.previewCheckout('buyer',input);
      const commit={...input,checkoutQuoteId:refreshed.checkoutQuoteId};
      const [first,second]=await Promise.all([service.checkout('buyer',commit),service.checkout('buyer',commit)]);
      assert.deepEqual(first.orderIds,second.orderIds);assert.equal(first.orderIds.length,2);
      assert.equal((await db.doc('products/productA').get()).data().stock,4);
      assert.equal((await db.doc('products/productB').get()).data().stock,4);
      const orders=await Promise.all(first.orderIds.map(id=>db.doc('orders/'+id).get()));
      const a=orders.find(d=>d.data().sellerId==='sellerA'),b=orders.find(d=>d.data().sellerId==='sellerB');
      await assert.rejects(()=>service.orderStatus('outsider',a.id,{requestId:'forged',status:'confirmed'}),e=>e.code==='forbidden');
      const cancellation={requestId:'cancelA',status:'cancelled'};
      await service.orderStatus('buyer',a.id,cancellation);await service.orderStatus('buyer',a.id,cancellation);
      assert.equal((await db.doc('products/productA').get()).data().stock,6);
      assert.equal((await db.doc('products/productB').get()).data().stock,4);
      for(const status of ['confirmed','preparing','ready_for_pickup','delivered'])await service.orderStatus('sellerB',b.id,{requestId:status,status});
      await assert.rejects(()=>service.orderStatus('sellerB',b.id,{requestId:'seller_complete',status:'completed'}),e=>e.code==='transition');
      await service.orderStatus('buyer',b.id,{requestId:'buyer_complete',status:'completed'});
      await assert.rejects(()=>service.orderStatus('buyer',b.id,{requestId:'late_cancel',status:'cancelled'}),e=>e.code==='transition');
      pass('Multi-store commit is idempotent; cancellation restores only its stock; pickup completion stays buyer-only');

      const outbox=await db.collection('notification_outbox').get();
      assert.ok(outbox.size>0&&outbox.size<=20);
      const commerceScope={selection:outbox.docs.map(d=>({collection:'notification_outbox',id:d.id})),allowedActorUids:['buyer','sellerA','sellerB'],allowedRecipientUids:['buyer','sellerA','sellerB'],dryRun:true};
      const dry=await service.processEvents(commerceScope);
      assert.equal(dry.planned,outbox.size);assert.equal(dry.failed,0);
      assert.equal((await rt.ref('Notifications').get()).exists(),false);
      const actual=await service.processEvents({...commerceScope,dryRun:false});
      assert.equal(actual.delivered,outbox.size);
      assert.equal((await service.processEvents({...commerceScope,dryRun:false})).delivered,0);
      pass('Actual checkout/status events pass strict delivery validation; scoped dry-run and retry never fan out or duplicate');

      await rt.ref('security_controls').set({chatMembershipReady:true,chatSecurityEpoch:'qa-outbox'});
      await service.session('buyer',{auth_time:Math.floor(Date.now()/1000)},'sellerA');
      await service.session('outsider',{auth_time:Math.floor(Date.now()/1000)});
      const follow={actorUid:'buyer',targetUid:'sellerA',type:'follow',createdAt:Date.now(),status:'pending'};
      await db.doc('social_events/collision').set(follow);
      await db.doc('notification_outbox/collision').set({...follow,type:'order',orderId:a.id});
      const collisions={selection:[{collection:'social_events',id:'collision'},{collection:'notification_outbox',id:'collision'}],allowedActorUids:['buyer'],allowedRecipientUids:['sellerA'],dryRun:false};
      assert.equal((await service.processEvents(collisions)).delivered,2);
      const recipient=client('sellerA').database(),outsider=client('outsider').database();
      const socialRef=recipient.ref('Notifications/sellerA/social_collision');
      assert.equal((await socialRef.get()).val().fromUid,'buyer');
      await assertSucceeds(socialRef.child('isRead').set(true));
      await assertFails(outsider.ref('Notifications/sellerA/social_collision').get());
      await assertFails(outsider.ref('Notifications/sellerA/social_collision/isRead').set(true));
      pass('Distinct notification namespaces work with real RTDB Rules; only the recipient can read/ack');

      await db.doc('social_events/fault').set(follow);
      let failOnce=true;
      const faultyDb={doc(key){const ref=db.doc(key);return {get:async()=>{
        const snap=await ref.get();
        if(key!=='social_events/fault')return snap;
        return {exists:snap.exists,id:snap.id,data:()=>snap.data(),ref:{path:ref.path,parent:ref.parent,update:async patch=>{
          if(failOnce){failOnce=false;throw Object.assign(Error('isolated post-commit ACK failure'),{code:'unavailable'});}
          return ref.update(patch);
        }}};
      }};}};
      const faultScope={selection:[{collection:'social_events',id:'fault'}],allowedActorUids:['buyer'],allowedRecipientUids:['sellerA'],dryRun:false};
      assert.equal((await createService({...options,db:faultyDb}).processEvents(faultScope)).failed,1);
      await recipient.ref('Notifications/sellerA/social_fault/isRead').set(true);
      await service.processEvents(faultScope);
      assert.equal((await recipient.ref('Notifications/sellerA/social_fault/isRead').get()).val(),true);
      assert.equal((await db.doc('social_events/fault').get()).data().status,'delivered');
      pass('Real notification commit followed by failed source ACK recovers without resetting recipient read state');

      await db.doc('social_events/notApproved').set({...follow,targetUid:'outsider'});
      const filtered=await service.processEvents({...faultScope,selection:[{collection:'social_events',id:'notApproved'}]});
      assert.equal(filtered.delivered,0);assert.equal(filtered.skipped,1);
      assert.equal((await rt.ref('Notifications/outsider').get()).exists(),false);
      assert.equal((await db.doc('social_events/notApproved').get()).data().status,'pending');
      pass('Explicit event selection still refuses an unapproved recipient and leaves its event untouched');

      const at=Date.now();
      await rt.ref().update({'Chats/buyer_sellerA/chatQA':{senderId:'buyer',receiverId:'sellerA',timestamp:at,type:'text',message:'QA delivery only'},
        'chat_delivery_events/chatQA':{roomId:'buyer_sellerA',messageId:'chatQA',actorUid:'buyer',createdAt:at,status:'pending'}});
      const chatScope={selection:[{collection:'chat_delivery_events',id:'chatQA'}],allowedActorUids:['buyer'],allowedRecipientUids:['sellerA'],dryRun:true};
      assert.equal((await service.processEvents(chatScope)).planned,1);
      assert.equal((await rt.ref('chat_delivery_events/chatQA/status').get()).val(),'pending');
      assert.equal((await service.processEvents({...chatScope,dryRun:false})).delivered,1);
      const chatNotice=(await recipient.ref('Notifications/sellerA/chat_chatQA').get()).val();
      assert.equal(chatNotice.fromUid,'buyer');assert.equal(chatNotice.roomId,'buyer_sellerA');
      pass('Scoped chat delivery keeps canonical actor/room payload; dry-run leaves queue and notifications untouched');

      await rt.ref().update({'Chats/buyer_outsider/unapprovedChat':{senderId:'buyer',receiverId:'outsider',timestamp:at,type:'text',message:'QA scope boundary'},
        'chat_delivery_events/unapprovedChat':{roomId:'buyer_outsider',messageId:'unapprovedChat',actorUid:'buyer',createdAt:at,status:'pending'}});
      const unapproved=await service.processEvents({...chatScope,dryRun:false,selection:[{collection:'chat_delivery_events',id:'unapprovedChat'}]});
      assert.equal(unapproved.skipped,1);
      assert.equal((await rt.ref('chat_delivery_events/unapprovedChat/status').get()).val(),'pending');
      pass('Scoped delivery cannot invalidate an unapproved recipient event even when its membership is invalid');

      const offer={version:2,itemPrice:7000,shippingFee:13000,grandTotal:20000,validUntil:Date.now()+60000,notes:'QA only',createdAt:Date.now()};
      await db.doc('products/quoteProduct').set({...((await db.doc('products/productA').get()).data()),id:'quoteProduct',saleType:'quote_required',stock:3});
      const quote={id:'quoteAccept',buyerId:'buyer',sellerId:'sellerA',productId:'quoteProduct',quantity:1,unit:'kg',status:'quoted',versions:[offer],currentVersion:2};
      await db.doc('quote_requests/quoteAccept').set(quote);
      await assert.rejects(()=>service.checkout('buyer',{version:1,contactPhone:'0900000000',deliveryAddress:'QA only'},'quoteAccept'),e=>e.code==='quote-stale');
      await assert.rejects(()=>service.checkout('outsider',{version:2,contactPhone:'0900000000',deliveryAddress:'QA only'},'quoteAccept'),e=>e.code==='quote');
      const accepted=await service.checkout('buyer',{version:2,contactPhone:'0900000000',deliveryAddress:'QA only'},'quoteAccept');
      assert.deepEqual((await service.checkout('buyer',{version:2,contactPhone:'0900000000',deliveryAddress:'QA only'},'quoteAccept')).orderIds,accepted.orderIds);
      assert.equal((await db.doc('orders/'+accepted.orderIds[0]).get()).data().grandTotal,20000);
      assert.equal((await db.doc('products/quoteProduct').get()).data().stock,2);
      await db.doc('quote_requests/quoteReject').set({...quote,id:'quoteReject'});
      await assert.rejects(()=>service.rejectQuote('outsider','quoteReject',{requestId:'reject',reason:'QA',expectedVersion:2,expectedStatus:'quoted'}),e=>e.code==='forbidden');
      const rejection={requestId:'reject',reason:'QA only',expectedVersion:2,expectedStatus:'quoted'};
      await service.rejectQuote('sellerA','quoteReject',rejection);await service.rejectQuote('sellerA','quoteReject',rejection);
      const rejectEvent='quote_quoteReject_reject';
      const rejectedScope={selection:[{collection:'notification_outbox',id:rejectEvent}],allowedActorUids:['sellerA'],allowedRecipientUids:['buyer'],dryRun:false};
      assert.equal((await service.processEvents(rejectedScope)).delivered,1);
      assert.equal((await rt.ref('Notifications/buyer/outbox_'+rejectEvent).get()).val().quoteId,'quoteReject');
      pass('Quote version/participant checks, canonical price, stock and acceptance retry; rejection delivers exactly to the counterpart');

      await db.doc('videos/socialVideo').set({videoId:'socialVideo',authorId:'sellerA',status:'active',isPublic:true,moderationStatus:'approved',totalLikes:0,totalComments:0});
      const saved=client('buyer').firestore().doc('users/buyer/saved_techniques/socialVideo');
      await assertSucceeds(saved.set({videoId:'socialVideo',savedAt:Date.now()}));
      await assertSucceeds(saved.get());
      await assertFails(client('outsider').firestore().doc(saved.path).get());
      await assertFails(client('outsider').firestore().doc(saved.path).set({videoId:'socialVideo',savedAt:Date.now()}));
      await assertFails(client('buyer').firestore().doc('social_events/forgedLike').set({actorUid:'buyer',targetUid:'sellerA',type:'like',videoId:'socialVideo',status:'pending',createdAt:firebase.firestore.FieldValue.serverTimestamp()}));
      await db.doc('videos/socialVideo').update({isPublic:false,moderationStatus:'rejected'});
      await assertSucceeds(saved.get());
      await assertSucceeds(saved.delete());
      await assertFails(saved.set({videoId:'socialVideo',savedAt:Date.now()}));
      pass('Saved reference is owner-only and removable after source withdrawal; rejected media and forged social notifications cannot be saved/sent');

      const baseProduct=(await db.doc('products/productA').get()).data();
      await db.doc('products/offsetQuantity').set({...baseProduct,stock:0.7,minOrderQuantity:0.3,quantityStep:0.2,isDecimalAllowed:true});
      const offsetInput={requestId:'offset_race',items:[{productId:'offsetQuantity',quantity:0.5}],shippingMethods:{sellerA:'farm_pickup'},contactPhone:'0900000000',deliveryAddress:''};
      for(const uid of ['buyer','outsider'])await db.doc('carts/'+uid).set({items:offsetInput.items});
      const contenders=await Promise.allSettled(['buyer','outsider'].map(uid=>service.checkout(uid,offsetInput)));
      assert.equal(contenders.filter(x=>x.status==='fulfilled').length,1);
      const loser=contenders.find(x=>x.status==='rejected');
      assert.equal(loser.reason.code,'out-of-stock');
      assert.ok(Math.abs((await db.doc('products/offsetQuantity').get()).data().stock-0.2)<1e-9);
      const winnerIndex=contenders.findIndex(x=>x.status==='fulfilled');
      const winner=['buyer','outsider'][winnerIndex],orderId=contenders[winnerIndex].value.orderIds[0];
      await Promise.all(['cancel_offset_1','cancel_offset_2'].map(requestId=>service.orderStatus(winner,orderId,{requestId,status:'cancelled'})));
      assert.ok(Math.abs((await db.doc('products/offsetQuantity').get()).data().stock-0.7)<1e-9);
      assert.equal((await db.doc('orders/'+orderId).get()).data().inventoryState,'released');
      pass('Minimum-based fractional quantity survives real transaction contention; one buyer wins stock and concurrent cancellation restores exactly once');

      for(const [pid,seller,store] of [['unsafeA','sellerA','storeA'],['unsafeB','sellerB','storeB']]){
        await db.doc('products/'+pid).set({...baseProduct,sellerId:seller,storeId:store,stock:2,listedPrice:Number.MAX_SAFE_INTEGER});
      }
      const unsafeInput={...offsetInput,requestId:'unsafe_aggregate',items:[{productId:'unsafeA',quantity:1},{productId:'unsafeB',quantity:1}],shippingMethods:{sellerA:'farm_pickup',sellerB:'farm_pickup'}};
      await db.doc('carts/buyer').set({items:unsafeInput.items});
      const beforeOrders=(await db.collection('orders').get()).size,beforeEvents=(await db.collection('notification_outbox').get()).size;
      for(const action of ['previewCheckout','checkout'])await assert.rejects(()=>service[action]('buyer',unsafeInput),e=>e.code==='total'&&e.status===422);
      assert.equal((await db.collection('orders').get()).size,beforeOrders);
      assert.equal((await db.collection('notification_outbox').get()).size,beforeEvents);
      for(const pid of ['unsafeA','unsafeB'])assert.equal((await db.doc('products/'+pid).get()).data().stock,2);
      assert.equal((await db.doc('carts/buyer/checkouts/unsafe_aggregate').get()).exists,false);
      pass('Unsafe multi-store aggregate is rejected before any Firestore reservation, order, receipt or outbox write');
    });
    await env.withSecurityRulesDisabled(async ctx=>{
      const db=ctx.firestore();
      const search=createOutlineService({db,auth:{},rtdb:ctx.database(),FieldValue:firebase.firestore.FieldValue});
      for(let i=0;i<21;i++)await db.doc('products/searchUnicode'+String(i).padStart(2,'0')).set({
        name:'Fixture Đà Lạt',status:'active',moderationStatus:'approved',searchPrefixes:['da lat'],
      });
      await db.doc('products/searchUnicodeHidden').set({name:'Hidden',status:'hidden',moderationStatus:'approved',searchPrefixes:['da lat']});
      await db.doc('products/searchUnicodePending').set({name:'Pending',status:'active',moderationStatus:'pending',searchPrefixes:['da lat']});
      const first=await search.search('buyer','  #ĐÀ   LẠT  ');
      assert.equal(first.products.length,20);
      const second=await search.search('buyer','Đa\u0300 La\u0323t',first.nextCursor);
      assert.equal(second.products.length,1);assert.equal(second.nextCursor,null);
      assert.equal(new Set([...first.products,...second.products].map(x=>x.id)).size,21);
      assert.ok([...first.products,...second.products].every(x=>!['searchUnicodeHidden','searchUnicodePending'].includes(x.id)));
      pass('Real Firestore multiword/decomposed Vietnamese search matches Flutter prefix semantics with stable pages and excludes hidden/pending products');
    });
    complete=true;
  }finally{
    fs.writeFileSync(path.join(root,'.tooling/chrome-acceptance/independent-flows-emulator-result.json'),JSON.stringify({outcome:complete?'PASS':'FAIL',projectId,layer:'Isolated real Firestore/RTDB emulators; mock Auth principals for Rules; trusted-service Auth lookup double',productionWrites:0,rows},null,2));
    await env.cleanup();
  }
}
main().then(()=>process.exit(0)).catch(e=>{console.error(e);process.exit(1)});
