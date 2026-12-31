'use strict';
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { createService } = require('../src/service.cjs');
const { createApp } = require('../src/server.cjs');

// Isolated transaction double: no Firebase initialization or network access.
function harness() {
  const records = new Map([
    ...['buyer', 'seller', 'outsider'].map(uid => [`users/${uid}`, { status: 'active', username: uid }]),
    ['stores/farm', { ownerId: 'seller', storeName: 'Synthetic farm', status: 'approved', operatingStatus: 'active', shippingConfiguration: { methods: [{ id: 'farm_pickup', fee: 0 }], pickupAddress: 'Synthetic pickup' } }],
    ['products/p', { name: 'Synthetic item', unit: 'kg', sellerId: 'seller', storeId: 'farm', status: 'active', moderationStatus: 'approved', saleType: 'fixed_price', stock: 3, variants: [], listedPrice: 1, quantityStep: 0.1, minOrderQuantity: 0.1, isDecimalAllowed: true }],
    ['carts/buyer', { items: [{ productId: 'p', quantity: 0.1, variantId: null }] }],
  ]);
  const copy = value => value === undefined ? undefined : structuredClone(value);
  let queue = Promise.resolve();
  const db = {
    collection(name) { return { where(field, op, value) { assert.equal(op, '=='); return { limit(max) { return { get: async () => ({ docs: [...records.entries()].filter(([p, d]) => p.split('/').length === 2 && p.startsWith(`${name}/`) && d[field] === value).slice(0, max).map(([p]) => db.doc(p)) }) }; } }; } }; },
    doc(path) { return { path, id: path.split('/').at(-1), get: async () => ({ exists: records.has(path), data: () => copy(records.get(path)) }), collection: name => ({ doc: id => db.doc(`${path}/${name}/${id}`) }) }; },
    runTransaction(fn) {
      const result = queue.then(async () => {
        const writes = [];
        const value = await fn({
          get: async ref => { assert.equal(writes.length, 0, 'Read after write'); return ref.get(); },
          set: (ref, data) => writes.push(() => records.set(ref.path, copy(data))),
          update: (ref, data) => writes.push(() => {
            assert.ok(records.has(ref.path));
            const next = copy(records.get(ref.path));
            for (const [key, value] of Object.entries(data)) next[key] = value?.appendFixture ? [...(next[key] ?? []), copy(value.appendFixture)] : copy(value);
            records.set(ref.path, next);
          }),
        });
        writes.forEach(write => write());
        return value;
      });
      queue = result.catch(() => {});
      return result;
    },
  };
  const service = createService({ db, rtdb: { ref() { throw Error('RTDB forbidden in money tests'); } }, auth: { getUser: async () => ({ disabled: false, tokensValidAfterTime: new Date(0).toISOString() }) }, now: () => 1000, FieldValue: { serverTimestamp: () => 1000, arrayUnion: value => ({ appendFixture: value }) } });
  const input = { requestId: 'money_1', items: [{ productId: 'p', quantity: 0.1 }], shippingMethods: { seller: 'farm_pickup' }, contactPhone: '0900000000', deliveryAddress: '' };
  return { records, service, input };
}

function regionalHarness() {
  const h = harness();
  h.records.get('products/p').listedPrice = 10000;
  h.records.get('stores/farm').shippingConfiguration = {
    coverageVersion: 2, provinces: [], revision: 2, pickupAddress: 'Fixture pickup',
    methods: [
      {id:'standard',name:'Standard',fee:41000,provinces:['*']},
      {id:'local_express',name:'Local',fee:27000,provinces:['Lâm Đồng']},
      {id:'seller_delivery',name:'Seller',fee:19000,provinces:['Lâm Đồng','Khánh Hòa']},
      {id:'farm_pickup',name:'Pickup',fee:0},
    ],
  };
  Object.assign(h.input, {shippingMethods:{seller:'standard'},deliveryAddress:'Fixture destination',
    deliveryAddressSnapshot:{province:'Hải Phòng',ward:'Fixture ward',detailAddress:'Fixture detail',recipientName:'Fixture buyer'}});
  return h;
}

test('V2 checkout scopes filter Hai Phong/Lam Dong, reject incomplete address, never write on failure', async () => {
  for (const [province, method, allowed] of [
    ['Hải Phòng','standard',true], ['Hải Phòng','local_express',false],
    ['Hải Phòng','seller_delivery',false], ['Tỉnh Lâm Đồng','local_express',true],
    ['Khánh Hòa','seller_delivery',true], [null,'farm_pickup',true],
  ]) {
    const {records,service,input}=regionalHarness();
    input.deliveryAddressSnapshot.province=province;input.shippingMethods.seller=method;
    const before=structuredClone(records);
    if (!allowed) {
      await assert.rejects(()=>service.previewCheckout('buyer',input),e=>e.code==='shipping-region');
      await assert.rejects(()=>service.checkout('buyer',input),e=>e.code==='shipping-region');
      assert.deepEqual(records,before);
    } else {
      const preview=await service.previewCheckout('buyer',input);
      assert.equal(records.get('products/p').stock,3);
      const result=await service.checkout('buyer',{...input,checkoutQuoteId:preview.checkoutQuoteId});
      const order=records.get(`orders/${result.orderIds[0]}`);
      assert.equal(order.shippingFee,{standard:41000,local_express:27000,seller_delivery:19000,farm_pickup:0}[method]);
    }
  }
  for(const field of ['province','ward','detailAddress','recipientName']) {
    const {records,service,input}=regionalHarness();input.deliveryAddressSnapshot[field]='';
    const before=structuredClone(records);
    await assert.rejects(()=>service.checkout('buyer',input),e=>['shipping-region','address'].includes(e.code));
    assert.deepEqual(records,before);
  }
});

test('V2 changed address/method rejects old price quote, concurrent retry creates one order', async () => {
  for(const change of ['province','method']) {
    const {records,service,input}=regionalHarness();
    const preview=await service.previewCheckout('buyer',input);
    if(change==='province') input.deliveryAddressSnapshot.province='Lâm Đồng';
    if(change==='province') input.deliveryAddress='Fixture changed destination';
    if(change==='method') input.shippingMethods.seller='farm_pickup';
    const before=structuredClone(records);
    await assert.rejects(()=>service.checkout('buyer',{...input,checkoutQuoteId:preview.checkoutQuoteId}),e=>e.code==='checkout-quote-changed');
    assert.deepEqual(records,before);
  }
  const {records,service,input}=regionalHarness();
  const preview=await service.previewCheckout('buyer',input);
  const request={...input,checkoutQuoteId:preview.checkoutQuoteId};
  const [a,b]=await Promise.all([service.checkout('buyer',request),service.checkout('buyer',request)]);
  assert.deepEqual(a,b);assert.equal(records.get('products/p').stock,2.9);
  assert.equal([...records.keys()].filter(k=>/^orders\/[^/]+$/.test(k)).length,1);
});

test('V2 multi-seller validates every scope atomically and charges once per seller', async () => {
  const {records,service,input}=regionalHarness();
  records.set('users/seller2',{status:'active'});
  records.set('stores/farm2',{...structuredClone(records.get('stores/farm')),ownerId:'seller2'});
  records.set('products/p2',{...structuredClone(records.get('products/p')),sellerId:'seller2',storeId:'farm2'});
  input.items.push({productId:'p2',quantity:0.1});input.shippingMethods.seller2='local_express';
  records.get('carts/buyer').items=structuredClone(input.items);
  const before=structuredClone(records);
  await assert.rejects(()=>service.checkout('buyer',input),e=>e.code==='shipping-region');
  assert.deepEqual(records,before);
  input.shippingMethods.seller2='standard';
  const preview=await service.previewCheckout('buyer',input);
  assert.equal(preview.shippingFee,82000);assert.equal(preview.groups.length,2);
  const {orderIds}=await service.checkout('buyer',{...input,checkoutQuoteId:preview.checkoutQuoteId});
  assert.equal(orderIds.length,2);
});

test('V2 two products from one seller share one configured delivery fee', async () => {
  const {records,service,input}=regionalHarness();
  records.set('products/p2',structuredClone(records.get('products/p')));
  input.items.push({productId:'p2',quantity:0.2});
  records.get('carts/buyer').items=structuredClone(input.items);
  const preview=await service.previewCheckout('buyer',input);
  assert.equal(preview.groups.length,1);assert.equal(preview.shippingFee,41000);
  assert.equal(preview.itemTotal,3000);assert.equal(preview.grandTotal,44000);
});

test('zero-rounded checkout and preview leave stock/cart/order/outbox unchanged', async () => {
  const { records, service, input } = harness();
  const before = structuredClone(records);
  for (const action of ['previewCheckout', 'checkout']) {
    await assert.rejects(() => service[action]('buyer', input), error => error.code === 'price' && error.status === 422);
    assert.deepEqual(records, before);
  }
});

test('legacy shipping name uses the existing catalogue without inventing a fee; unknown unnamed method fails before writes', async () => {
  const {records,service,input}=harness();
  records.get('products/p').listedPrice=10000;
  const {orderIds:[id]}=await service.checkout('buyer',input);
  const order=records.get(`orders/${id}`);
  assert.equal(order.shippingMethodName,'Nhận trực tiếp tại nhà vườn');
  assert.equal(order.shippingFee,0);
  const invalid=harness();invalid.records.get('products/p').listedPrice=10000;
  invalid.records.get('stores/farm').shippingConfiguration={methods:[{id:'unmapped',fee:1234}],provinces:['*']};
  invalid.input.shippingMethods={seller:'unmapped'};invalid.input.deliveryAddress='Existing destination';
  const before=structuredClone(invalid.records);
  await assert.rejects(()=>invalid.service.checkout('buyer',invalid.input),e=>e.code==='shipping');
  assert.deepEqual(invalid.records,before);
});

test('quote rejection requires reviewed version/status and preserves newer offers without writes', async () => {
  const {records,service}=harness();
  records.set('quote_requests/q',{buyerId:'buyer',sellerId:'seller',status:'quoted',currentVersion:3});
  const before=structuredClone(records);
  await assert.rejects(()=>service.rejectQuote('buyer','q',{requestId:'r'}),e=>e.code==='quote-preimage');
  await assert.rejects(()=>service.rejectQuote('buyer','q',{requestId:'r',expectedVersion:2,expectedStatus:'quoted'}),e=>e.code==='quote-stale');
  await assert.rejects(()=>service.rejectQuote('seller','q',{requestId:'r',expectedVersion:3,expectedStatus:'pending'}),e=>e.code==='quote-stale');
  assert.deepEqual(records,before);
});

test('quote rejection replay is idempotent and binds the receipt to the reviewed preimage', async () => {
  const {records,service}=harness();
  records.set('quote_requests/q',{buyerId:'buyer',sellerId:'seller',status:'quoted',currentVersion:2});
  const input={requestId:'reject',expectedVersion:2,expectedStatus:'quoted',reason:'Actual decision'};
  await service.rejectQuote('buyer','q',input);
  const after=structuredClone(records);
  await service.rejectQuote('buyer','q',input);
  assert.deepEqual(records,after);
  assert.equal(records.get('notification_outbox/quote_q_reject').targetUid,'seller');
  assert.equal(records.get('quote_requests/q').currentVersion,2);
  await assert.rejects(()=>service.rejectQuote('buyer','q',{...input,expectedVersion:3}),e=>e.code==='idempotency-conflict');
  await assert.rejects(()=>service.rejectQuote('outsider','q',input),e=>e.code==='forbidden');
  assert.deepEqual(records,after);
});

test('same-clock order history protects stale actions and preserves repeated delivery attempts without invented times', async () => {
  const {records,service,input}=harness();
  records.get('products/p').listedPrice=10000;
  records.get('stores/farm').shippingConfiguration={methods:[{id:'seller_delivery',fee:0}],provinces:['*']};
  input.shippingMethods={seller:'seller_delivery'};input.deliveryAddress='Existing destination';
  const {orderIds:[orderId]}=await service.checkout('buyer',input);
  const path=`orders/${orderId}`, read=()=>records.get(path);
  const loaded={updatedAt:read().updatedAt,count:read().shipmentTimeline.length};
  await service.orderStatus('seller',orderId,{requestId:'confirm',status:'confirmed',expectedUpdatedAt:loaded.updatedAt,expectedTimelineLength:loaded.count});
  assert.equal(read().updatedAt,loaded.updatedAt,'real clock is unchanged in this fixture');
  const before=structuredClone(records);
  await assert.rejects(()=>service.orderStatus('buyer',orderId,{requestId:'stale_cancel',status:'cancelled',expectedUpdatedAt:loaded.updatedAt,expectedTimelineLength:loaded.count}),e=>e.code==='order-version');
  assert.deepEqual(records,before);
  let sequence=0;
  async function move(uid,status){
    const request={requestId:`move_${++sequence}`,status,expectedUpdatedAt:read().updatedAt,expectedTimelineLength:read().shipmentTimeline.length};
    await service.orderStatus(uid,orderId,request);
    const saved=structuredClone(records);
    await service.orderStatus(uid,orderId,request);
    assert.deepEqual(records,saved,'same action replay never appends history or changes inventory');
  }
  await move('seller','preparing');await move('seller','shipping');
  await move('seller','delivery_failed');await move('seller','shipping');
  assert.equal(read().shipmentTimeline.filter(e=>e.status==='shipping').length,2);
  await move('seller','delivered');
  await assert.rejects(()=>service.orderStatus('seller',orderId,{requestId:'seller_complete',status:'completed'}),e=>e.code==='transition');
  await move('buyer','completed');
  assert.equal(read().status,'completed');
  assert.ok(read().shipmentTimeline.every(e=>e.timestamp===1000),'all event times come from the supplied real clock');
  assert.equal(records.get('products/p').stock,2.9);
  assert.equal(read().inventoryState,'reserved');
});

test('accepted quote follows the same delivery/completion service and preserves frozen terms after product changes', async () => {
  const {records,service}=harness();
  Object.assign(records.get('products/p'),{saleType:'quote_required',listedPrice:20000});
  const offer={version:2,itemPrice:12000,shippingFee:3000,grandTotal:4200,validUntil:100000};
  records.set('quote_requests/q',{buyerId:'buyer',sellerId:'seller',productId:'p',unit:'kg',quantity:0.1,status:'quoted',currentVersion:2,versions:[offer]});
  const {orderIds:[orderId]}=await service.checkout('buyer',{version:2,contactPhone:'0900000000',deliveryAddress:'Agreed destination'},'q');
  const path=`orders/${orderId}`, snapshot=structuredClone(records.get(path));
  Object.assign(records.get('products/p'),{listedPrice:99999,name:'Changed listing',stock:50});
  records.get('stores/farm').operatingStatus='closed';
  for(const [uid,status] of [['seller','preparing'],['seller','shipping'],['seller','delivered'],['buyer','completed']]){
    const current=records.get(path);
    await service.orderStatus(uid,orderId,{requestId:`quote_${status}`,status,expectedUpdatedAt:current.updatedAt,expectedTimelineLength:current.shipmentTimeline.length});
  }
  const done=records.get(path);
  assert.deepEqual(done.items,snapshot.items);
  for(const field of ['itemTotal','shippingFee','grandTotal','acceptedQuote','deliveryAddress','shippingConditionsSnapshot'])assert.deepEqual(done[field],snapshot[field],field);
  assert.equal(done.status,'completed');assert.equal(records.get('products/p').stock,50);
  assert.equal(records.get('quote_requests/q').orderId,orderId);
});

test('malformed cart rows, quote versions and shipping configuration fail without writes', async () => {
  for (const defect of ['row', 'versions', 'methods', 'method-entry', 'province']) {
    const { records, service, input } = harness();
    records.get('products/p').listedPrice = 10000;
    let quoteId;
    if (defect === 'row') input.items = [null];
    if (defect === 'versions') {
      quoteId = 'malformed';
      records.set('quote_requests/malformed', { buyerId: 'buyer', status: 'quoted', versions: {} });
    }
    const config = records.get('stores/farm').shippingConfiguration;
    if (defect === 'methods') config.methods = {};
    if (defect === 'method-entry') config.methods = [null];
    if (defect === 'province') {
      config.methods = [{ id: 'delivery', fee: 0 }];
      config.provinces = [null, 42];
      input.shippingMethods = { seller: 'delivery' };
      input.deliveryAddress = 'Synthetic delivery';
      input.deliveryAddressSnapshot = { province: 'Synthetic province' };
    }
    const before = structuredClone(records);
    await assert.rejects(() => service.checkout('buyer', input, quoteId),
      error => typeof error.code === 'string' && error.status >= 400 && error.status < 500,
      defect);
    assert.deepEqual(records, before, defect);
  }
});

test('zero-rounded accepted quote cannot consume stock or change quote state', async () => {
  const { records, service } = harness();
  records.get('products/p').saleType = 'quote_required';
  records.set('quote_requests/q', { buyerId: 'buyer', sellerId: 'seller', productId: 'p', unit: 'kg', quantity: 0.1, status: 'quoted', currentVersion: 1, versions: [{ version: 1, itemPrice: 1, shippingFee: 0, grandTotal: 0, validUntil: 100000 }] });
  const before = structuredClone(records);
  await assert.rejects(() => service.checkout('buyer', { version: 1, contactPhone: '0900000000', deliveryAddress: '' }, 'q'), error => error.code === 'price');
  assert.deepEqual(records, before);
});

test('valid fractional preview/retry/cancellation retain totals, one order and exact restock', async () => {
  const { records, service, input } = harness();
  records.get('products/p').listedPrice = 10000;
  const preview = await service.previewCheckout('buyer', input);
  assert.equal(preview.grandTotal, 1000);
  assert.equal(records.get('products/p').stock, 3);
  const request = { ...input, checkoutQuoteId: preview.checkoutQuoteId };
  const [first, retry] = await Promise.all([service.checkout('buyer', request), service.checkout('buyer', request)]);
  assert.deepEqual(first, retry);
  assert.equal([...records.keys()].filter(path => /^orders\/[^/]+$/.test(path)).length, 1);
  assert.ok(Math.abs(records.get('products/p').stock - 2.9) < 1e-9);
  const orderId = first.orderIds[0];
  assert.equal(records.get(`orders/${orderId}`).grandTotal, 1000);
  assert.equal(records.get(`orders/${orderId}`).status, 'pending_seller_confirmation');
  assert.match(records.get(`orders/${orderId}`).shipmentTimeline[0].description,
    /chờ người bán xác nhận/);
  const cancel = { requestId: 'cancel_1', status: 'cancelled' };
  await service.orderStatus('buyer', orderId, cancel);
  await service.orderStatus('buyer', orderId, cancel);
  await service.orderStatus('buyer', orderId, { ...cancel, requestId: 'cancel_2' });
  assert.equal(records.get('products/p').stock, 3);
  const before = structuredClone(records);
  await assert.rejects(() => service.orderStatus('outsider', orderId, { ...cancel, requestId: 'outsider_1' }), error => error.status === 403);
  assert.deepEqual(records, before);
});

test('HTTP boundary returns controlled 422/409 for money and legacy inventory defects', async () => {
  const { records, service, input } = harness();
  const app = createApp({ service, auth: { verifyIdToken: async () => ({ uid: 'buyer' }) }, log: () => {} });
  const server = app.listen(0, '127.0.0.1');
  await new Promise(resolve => server.once('listening', resolve));
  const post = () => fetch(`http://127.0.0.1:${server.address().port}/v1/checkout`, { method: 'POST', headers: { Authorization: 'Bearer isolated-test-only', 'Content-Type': 'application/json' }, body: JSON.stringify(input) });
  try {
    let response = await post();
    assert.equal(response.status, 422);
    assert.equal((await response.json()).code, 'price');
    records.get('products/p').variants = {};
    response = await post();
    assert.equal(response.status, 409);
    assert.equal((await response.json()).code, 'legacy-inventory');
    assert.equal(records.get('products/p').stock, 3);
    records.get('products/p').variants = [];
    records.get('products/p').listedPrice = 10000;
    input.items = [null];
    response = await post();
    assert.equal(response.status, 400);
    assert.equal((await response.json()).code, 'cart');
    input.items = [{ productId: 'p', quantity: 0.1 }];
    records.get('stores/farm').shippingConfiguration.methods = {};
    response = await post();
    assert.equal(response.status, 409);
    assert.equal((await response.json()).code, 'shipping');
    assert.equal(records.get('products/p').stock, 3);
  } finally { await new Promise(resolve => server.close(resolve)); }
});

test('expired or changed checkout terms cannot reserve inventory', async () => {
  for (const change of ['expiry', 'price', 'shipping', 'stock']) {
    const { records, service, input } = harness();
    records.get('products/p').listedPrice = 10000;
    const preview = await service.previewCheckout('buyer', input);
    if (change === 'expiry') records.get(`carts/buyer/checkout_quotes/${preview.checkoutQuoteId}`).expiresAtMs = 999;
    if (change === 'price') records.get('products/p').listedPrice = 20000;
    if (change === 'shipping') records.get('stores/farm').shippingConfiguration.methods[0].fee = 5000;
    if (change === 'stock') records.get('products/p').stock = 0;
    const before = structuredClone(records);
    await assert.rejects(() => service.checkout('buyer', { ...input, checkoutQuoteId: preview.checkoutQuoteId }),
      error => ['checkout-quote-expired', 'checkout-quote-changed', 'out-of-stock'].includes(error.code), change);
    assert.deepEqual(records, before, change);
  }
});

test('multi-seller aggregate cannot exceed safe money even when individual orders fit', async () => {
  const { records, service, input } = harness();
  const product = records.get('products/p');
  Object.assign(product, { listedPrice: Number.MAX_SAFE_INTEGER, minOrderQuantity: 1, quantityStep: 1 });
  records.set('users/seller2', { status: 'active' });
  records.set('stores/farm2', { ...structuredClone(records.get('stores/farm')), ownerId: 'seller2' });
  records.set('products/p2', { ...product, sellerId: 'seller2', storeId: 'farm2' });
  input.items = [{ productId: 'p', quantity: 1 }, { productId: 'p2', quantity: 1 }];
  input.shippingMethods.seller2 = 'farm_pickup';
  records.get('carts/buyer').items = structuredClone(input.items);
  for (const action of ['previewCheckout', 'checkout']) {
    const before = structuredClone(records);
    await assert.rejects(() => service[action]('buyer', input), error => error.code === 'total');
    assert.deepEqual(records, before);
  }
});

for (const pickup of [true, false]) {
  test(`${pickup ? 'pickup' : 'delivery'} lifecycle preserves inventory, participant permissions and terminal state`, async () => {
    const { records, service, input } = harness();
    records.get('products/p').listedPrice = 10000;
    if (!pickup) {
      records.get('stores/farm').shippingConfiguration = { methods: [{ id: 'seller_delivery', fee: 3000 }], provinces: ['Synthetic province'] };
      input.shippingMethods.seller = 'seller_delivery';
      input.deliveryAddress = 'Synthetic address';
      input.deliveryAddressSnapshot = { province: 'Synthetic province' };
    }
    const { orderIds: [orderId] } = await service.checkout('buyer', input);
    let request = 0;
    const move = (uid, status) => service.orderStatus(uid, orderId, { requestId: `step_${++request}`, status });
    const denied = async (uid, status) => {
      const before = structuredClone(records);
      await assert.rejects(() => move(uid, status), e => ['transition', 'forbidden'].includes(e.code));
      assert.deepEqual(records, before);
    };
    await denied('buyer', 'confirmed');
    await denied('outsider', 'cancelled');
    await move('seller', 'confirmed');
    await move('seller', 'preparing');
    if (pickup) {
      await denied('seller', 'shipping');
      await move('seller', 'ready_for_pickup');
    } else {
      await denied('seller', 'ready_for_pickup');
      await move('seller', 'shipping');
      await move('seller', 'delivery_failed');
      await move('seller', 'shipping');
    }
    await move('seller', 'delivered');
    await denied('seller', 'completed');
    await move('buyer', 'completed');
    await denied('buyer', 'cancelled');
    await denied('seller', 'returned');
    assert.ok(Math.abs(records.get('products/p').stock - 2.9) < 1e-9);
    assert.equal(records.get(`orders/${orderId}`).inventoryState, 'reserved');
  });
}

test('return and concurrent retry release only the original reservation once', async () => {
  const { records, service, input } = harness();
  records.get('products/p').listedPrice = 10000;
  const { orderIds: [orderId] } = await service.checkout('buyer', input);
  for (const status of ['confirmed', 'preparing', 'ready_for_pickup', 'delivered']) {
    await service.orderStatus('seller', orderId, { requestId: status, status });
  }
  await service.orderStatus('buyer', orderId, { requestId: 'return_request', status: 'return_requested' });
  const before = structuredClone(records);
  await assert.rejects(() => service.orderStatus('buyer', orderId, { requestId: 'buyer_return', status: 'returned' }), e => e.code === 'transition');
  assert.deepEqual(records, before);
  // Restocking must not depend on a seller's subsequent quantity policy or price.
  Object.assign(records.get('products/p'), { listedPrice: undefined, quantityStep: undefined });
  await Promise.all(['return_1', 'return_1', 'return_2'].map(requestId => service.orderStatus('seller', orderId, { requestId, status: 'returned' })));
  assert.equal(records.get('products/p').stock, 3);
  assert.equal(records.get(`orders/${orderId}`).inventoryState, 'released');
});


test('stale order snapshot and malformed legacy receipt reject atomically with stable codes', async () => {
  const { records, service, input } = harness();
  records.get('products/p').listedPrice = 10000;
  const { orderIds: [orderId] } = await service.checkout('buyer', input);
  const path = `orders/${orderId}`;
  const before = structuredClone(records);
  await assert.rejects(() => service.orderStatus('seller', orderId, { requestId: 'stale_status', status: 'confirmed', expectedUpdatedAt: 999 }), e => e.code === 'order-version' && e.status === 409);
  assert.deepEqual(records, before);
  const receipt = records.get(records.get(path).receiptPath);
  receipt.orderIds = {};
  const malformed = structuredClone(records);
  await assert.rejects(() => service.orderStatus('seller', orderId, { requestId: 'bad_receipt', status: 'confirmed', expectedUpdatedAt: 1000 }), e => e.code === 'legacy-order' && e.status === 409);
  assert.deepEqual(records, malformed);
});


test('order processing preflight reads only participant evidence without exposing other order IDs', async () => {
  const { records, service, input } = harness();
  records.get('products/p').listedPrice = 10000;
  const { orderIds: [orderId] } = await service.checkout('buyer', input);
  const before = structuredClone(records);
  assert.equal((await service.orderProcessingState('seller', orderId)).blockedCode, null);
  await assert.rejects(() => service.orderProcessingState('outsider', orderId), e => e.status === 403);
  assert.deepEqual(records, before);
  const o = records.get(`orders/${orderId}`);o.contractVersion = 2;delete o.receiptPath;
  const state = await service.orderProcessingState('seller', orderId);
  assert.equal(state.blockedCode, 'legacy-order');assert.equal(state.receipt.referencesOrder, true);
  assert.equal(Object.hasOwn(state.receipt, 'orderIds'), false);
});


test('checkout resolves only an absent owner-UID store alias and rejects ambiguity or foreign ownership', async () => {
  for (const defect of ['none','ambiguous','foreign']) {
    const { records, service, input } = harness();
    Object.assign(records.get('products/p'), {storeId:'seller',listedPrice:10000});
    if (defect==='ambiguous') records.set('stores/other',structuredClone(records.get('stores/farm')));
    if (defect==='foreign') records.set('stores/seller',{...structuredClone(records.get('stores/farm')),ownerId:'outsider'});
    const before=structuredClone(records);
    if (defect==='none') {
      const result=await service.previewCheckout('buyer',input);
      assert.equal(result.groups[0].storeId,'farm');
      assert.deepEqual(records.get('products/p'),before.get('products/p'));
      assert.deepEqual(records.get('carts/buyer'),before.get('carts/buyer'));
    } else {
      await assert.rejects(()=>service.previewCheckout('buyer',input),e=>e.code==='store');
      assert.deepEqual(records,before);
    }
  }
});


async function reviewedLegacyOrder() {
  const f=harness();f.records.get('products/p').listedPrice=10000;
  const {orderIds:[currentId]}=await f.service.checkout('buyer',f.input);
  const order=f.records.get(`orders/${currentId}`),orderId=`${order.checkoutId}_${order.sellerId}`;
  const receiptPath=order.receiptPath;
  Object.assign(order,{id:orderId,contractVersion:2,legacyReservationSource:'checkout_receipt_and_legacy_transaction_contract',legacyReservationReviewedAt:1000});
  delete order.receiptPath;f.records.delete(`orders/${currentId}`);f.records.set(`orders/${orderId}`,order);
  f.records.set(receiptPath,{buyerId:'buyer',orderIds:[orderId],createdAt:order.createdAt});
  return {...f,orderId,order,receiptPath};
}

test('reviewed contract2 continues lifecycle and return once without rewriting receipt or frozen terms',async()=>{
  const f=await reviewedLegacyOrder();const original=structuredClone(f.order),receipt=structuredClone(f.records.get(f.receiptPath));
  const state=await f.service.orderProcessingState('seller',f.orderId);
  assert.equal(state.blockedCode,null);assert.equal(state.reservationEvidence.contract,'reviewed-v2');
  let n=0;const move=(uid,status)=>f.service.orderStatus(uid,f.orderId,{requestId:`legacy_${++n}`,status});
  await assert.rejects(()=>move('outsider','confirmed'),e=>e.status===403);
  for(const status of ['confirmed','preparing','ready_for_pickup','delivered'])await move('seller',status);
  await move('buyer','return_requested');await move('seller','returned');await move('seller','returned');
  assert.equal(f.records.get('products/p').stock,3);
  const result=f.records.get(`orders/${f.orderId}`);
  for(const key of ['contractVersion','itemTotal','shippingFee','grandTotal','items','shippingConditionsSnapshot','legacyReservationSource','legacyReservationReviewedAt'])assert.deepEqual(result[key],original[key]);
  assert.equal(Object.hasOwn(result,'receiptPath'),false);assert.equal(result.inventoryState,'released');
  assert.deepEqual(f.records.get(f.receiptPath),receipt);
});

test('reviewed contract2 supports Buyer completion and repeated cancellation without double restock',async()=>{
  for(const cancel of [true,false]){
    const f=await reviewedLegacyOrder();let n=0;
    const move=(uid,status)=>f.service.orderStatus(uid,f.orderId,{requestId:`step_${++n}`,status});
    if(cancel){await move('seller','confirmed');await move('buyer','cancelled');await move('buyer','cancelled');assert.equal(f.records.get('products/p').stock,3);}
    else{for(const status of ['confirmed','preparing','ready_for_pickup','delivered'])await move('seller',status);await move('buyer','completed');assert.ok(Math.abs(f.records.get('products/p').stock-2.9)<1e-9);}
  }
});

test('contract2 never infers missing reservation proof or accepts mismatched legacy snapshots',async()=>{
  for(const defect of ['receipt','buyer','reference','review','future-review','state','totals','receipt-path','version']){
    const f=await reviewedLegacyOrder();const r=f.records.get(f.receiptPath);
    if(defect==='receipt')f.records.delete(f.receiptPath);
    if(defect==='buyer')r.buyerId='outsider';
    if(defect==='reference')r.orderIds=[];
    if(defect==='review')delete f.order.legacyReservationSource;
    if(defect==='future-review')f.order.legacyReservationReviewedAt=1001;
    if(defect==='state')f.order.inventoryReserved=false;
    if(defect==='totals')f.order.grandTotal++;
    if(defect==='receipt-path')f.order.receiptPath='carts/outsider/checkouts/private';
    if(defect==='version')f.order.contractVersion=3;
    const before=structuredClone(f.records);
    assert.equal((await f.service.orderProcessingState('seller',f.orderId)).blockedCode,'legacy-order');
    await assert.rejects(()=>f.service.orderStatus('seller',f.orderId,{requestId:'blocked',status:'confirmed'}),e=>e.code==='legacy-order');
    assert.deepEqual(f.records,before);
  }
});
