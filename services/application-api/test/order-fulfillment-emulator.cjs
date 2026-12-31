'use strict';
// Focused SDK transaction regression. Emulator-only, no Auth accounts, media,
// API8081 calls, delivery runners or production credentials.
const assert=require('node:assert/strict');
const {initializeApp,deleteApp}=require('firebase-admin/app');
const {getFirestore}=require('firebase-admin/firestore');
const {createService}=require('../src/service.cjs');

async function main(){
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST,'127.0.0.1:8217');
  assert.ok(!process.env.GOOGLE_APPLICATION_CREDENTIALS);
  const projectId='demo-vifarm-fulfillment';
  assert.equal(process.env.GCLOUD_PROJECT,projectId);
  const app=initializeApp({projectId},'fulfillment-isolated');
  const db=getFirestore(app);
  const service=createService({db,
    auth:{getUser:async()=>({disabled:false,tokensValidAfterTime:new Date(0).toISOString()})},
    rtdb:{ref(){throw Error('RTDB and notification delivery forbidden in this regression');}},
    now:()=>1000,log:()=>{},
  });
  const read=async id=>(await db.doc(`orders/${id}`).get()).data();
  let seq=0;
  async function move(uid,id,status){
    const before=await read(id);
    const request={requestId:`step_${++seq}`,status,expectedUpdatedAt:before.updatedAt,expectedTimelineLength:before.shipmentTimeline.length};
    await service.orderStatus(uid,id,request);
    await service.orderStatus(uid,id,request);
  }
  try{
    for(const uid of ['buyer','seller','outsider'])await db.doc(`users/${uid}`).set({status:'active',role:'user',username:uid});
    await db.doc('stores/farm').set({ownerId:'seller',storeName:'Isolated farm',status:'approved',operatingStatus:'active',
      shippingConfiguration:{methods:[{id:'seller_delivery',fee:1000},{id:'farm_pickup',fee:0}],provinces:['*'],pickupAddress:'Isolated pickup'}});
    const product={name:'Isolated crop',unit:'kg',sellerId:'seller',storeId:'farm',status:'active',moderationStatus:'approved',saleType:'fixed_price',listedPrice:10000,stock:12,variants:[],minOrderQuantity:1,quantityStep:1,isDecimalAllowed:false};
    await db.doc('products/p').set(product);
    const input={requestId:'direct',items:[{productId:'p',quantity:1}],shippingMethods:{seller:'seller_delivery'},contactPhone:'0900000000',deliveryAddress:'Isolated destination',deliveryAddressSnapshot:{province:'Isolated region'}};
    await db.doc('carts/buyer').set({items:input.items});
    const first=await service.checkout('buyer',input),id=first.orderIds[0];
    assert.deepEqual(await service.checkout('buyer',input),first);
    await move('seller',id,'confirmed');
    await assert.rejects(()=>service.orderStatus('buyer',id,{requestId:'stale',status:'cancelled',expectedUpdatedAt:1000,expectedTimelineLength:1}),e=>e.code==='order-version');
    for(const status of ['preparing','shipping','delivery_failed','shipping','delivered'])await move('seller',id,status);
    await assert.rejects(()=>service.orderStatus('seller',id,{requestId:'wrong_completion',status:'completed'}),e=>e.code==='transition');
    await move('buyer',id,'completed');
    const done=await read(id);
    assert.equal(done.shipmentTimeline.length,8);
    assert.equal(done.shipmentTimeline.filter(e=>e.status==='shipping').length,2);
    assert.ok(done.shipmentTimeline.every(e=>e.timestamp===1000));
    assert.equal((await db.doc('products/p').get()).data().stock,11);
    console.log('PASS Real Firestore direct lifecycle, repeated delivery attempts and idempotent history at the same clock');

    await db.doc('carts/buyer').set({items:input.items});
    const raceId=(await service.checkout('buyer',{...input,requestId:'race'})).orderIds[0];
    const race=await read(raceId);
    const outcomes=await Promise.allSettled([['seller','confirmed'],['buyer','cancelled']].map(([uid,status])=>service.orderStatus(uid,raceId,
      {requestId:`race_${status}`,status,expectedUpdatedAt:race.updatedAt,expectedTimelineLength:race.shipmentTimeline.length})));
    assert.equal(outcomes.filter(r=>r.status==='fulfilled').length,1);
    assert.equal(outcomes.find(r=>r.status==='rejected').reason.code,'order-version');
    const winner=await read(raceId);
    assert.equal(winner.shipmentTimeline.length,2);
    assert.equal((await db.doc('products/p').get()).data().stock,winner.status==='cancelled'?11:10);
    console.log('PASS Real Firestore contention commits one competing intent and preserves stock');

    await db.doc('products/q').set({...product,saleType:'quote_required',stock:5});
    const offer={version:2,itemPrice:20000,shippingFee:1000,grandTotal:21000,validUntil:10000};
    for(const qid of ['accepted','returning']){
      await db.doc(`quote_requests/${qid}`).set({buyerId:'buyer',sellerId:'seller',productId:'q',quantity:1,unit:'kg',status:'quoted',currentVersion:2,versions:[offer]});
      const orderId=(await service.checkout('buyer',{version:2,contactPhone:'0900000000',deliveryAddress:'Agreed destination'},qid)).orderIds[0];
      const frozen=await read(orderId);
      await move('seller',orderId,'preparing');await move('seller',orderId,'shipping');
      if(qid==='accepted'){
        await db.doc('products/q').update({name:'Changed listing',listedPrice:99999});
        await move('seller',orderId,'delivered');await move('buyer',orderId,'completed');
      }else{
        await move('buyer',orderId,'return_requested');await move('seller',orderId,'returned');
        await service.orderStatus('seller',orderId,{requestId:'another_return',status:'returned'});
      }
      const after=await read(orderId);
      for(const field of ['items','itemTotal','shippingFee','grandTotal','acceptedQuote','deliveryAddress'])assert.deepEqual(after[field],frozen[field]);
    }
    assert.equal((await db.doc('products/q').get()).data().stock,4);
    console.log('PASS Real Firestore quote orders share delivery/completion/return, frozen snapshots and exactly-once restock');
    console.log(JSON.stringify({status:'PASS_SDK_EMULATOR',groups:3,projectId,productionWrites:0,auth:'isolated account lookup stub; not full Auth/UI acceptance',outboxDeliveryRuns:0}));
  }finally{await db.terminate();await deleteApp(app);}
}
setTimeout(()=>{console.error('Isolated SDK regression timeout; acceptance unverified');process.exit(2)},60000).unref();
main().then(()=>process.exit(0)).catch(error=>{console.error(error.stack);process.exit(1)});
