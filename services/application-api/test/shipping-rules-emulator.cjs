'use strict';
const fs = require('node:fs');
const path = require('node:path');
const assert = require('node:assert/strict');
const { initializeTestEnvironment, assertSucceeds, assertFails } = require('@firebase/rules-unit-testing');

async function main() {
  assert.equal(process.env.FIRESTORE_EMULATOR_HOST, '127.0.0.1:8217');
  assert.ok(!process.env.GOOGLE_APPLICATION_CREDENTIALS);
  const env = await initializeTestEnvironment({projectId:'demo-vifarm-usb-shipping',firestore:{
    host:'127.0.0.1',port:8217,rules:fs.readFileSync(path.resolve(__dirname,'../../../firebase/firestore.rules'),'utf8'),
  }});
  let passed = 0;
  const success = async p => {await assertSucceeds(p); passed++;};
  const denied = async p => {await assertFails(p); passed++;};
  try {
    await env.withSecurityRulesDisabled(async ctx => {
      const db=ctx.firestore();
      for(const uid of ['owner','other']) await db.doc(`users/${uid}`).set({userId:uid,role:'user',status:'active'});
      await db.doc('stores/farm').set({ownerId:'owner',status:'approved',operatingStatus:'active'});
    });
    const owner=env.authenticatedContext('owner').firestore().doc('stores/farm');
    const other=env.authenticatedContext('other').firestore().doc('stores/farm');
    const guest=env.unauthenticatedContext().firestore().doc('stores/farm');
    const legacy={revision:1,methods:[{id:'standard',name:'Fixture',fee:47000}],provinces:['Lâm Đồng'],pickupAddress:'',conditions:'',preparationTime:''};
    await success(owner.update({shippingConfiguration:legacy}));
    await denied(other.update({shippingConfiguration:legacy}));
    await denied(guest.update({shippingConfiguration:legacy}));
    const v2={...legacy,coverageVersion:2,revision:2,provinces:[],methods:[
      {id:'standard',name:'Fixture standard',fee:41000,provinces:['*']},
      {id:'local_express',name:'Fixture local',fee:27000,provinces:['Lâm Đồng']},
      {id:'seller_delivery',name:'Fixture seller',fee:19000,provinces:['Lâm Đồng']},
      {id:'farm_pickup',name:'Fixture pickup',fee:0},
    ],pickupAddress:'Fixture pickup'};
    await success(owner.update({shippingConfiguration:v2}));
    await denied(other.update({shippingConfiguration:v2}));
    await denied(owner.update({shippingConfiguration:legacy}));
    for(const kind of ['global-express','global-seller','empty','negative-fee','unknown-version','legacy-scope','pickup-address']) {
      const bad=structuredClone(v2);
      if(kind==='global-express') bad.methods[1].provinces=['*'];
      if(kind==='global-seller') bad.methods[2].provinces=['*'];
      if(kind==='empty') bad.methods[0].provinces=[];
      if(kind==='negative-fee') bad.methods[0].fee=-1;
      if(kind==='unknown-version') bad.coverageVersion=3;
      if(kind==='legacy-scope') bad.provinces=['*'];
      if(kind==='pickup-address') bad.pickupAddress='';
      await denied(owner.update({shippingConfiguration:bad}));
    }
    // Every rejected mutation leaves the last legitimate fee/scope unchanged.
    assert.deepEqual((await owner.get()).data().shippingConfiguration,v2);
    console.log(JSON.stringify({suite:'shipping-rules',projectId:'demo-vifarm-usb-shipping',passed,productionWrites:0}));
  } finally { await env.cleanup(); }
}
main().catch(error=>{console.error(error);process.exitCode=1;});
