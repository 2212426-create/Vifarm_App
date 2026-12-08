# Transaction integrity — code references

Các dòng mã của bản bàn giao; working tree chưa commit.

## lib/features/orders/repositories/order_repository.dart

- [lib/features/orders/repositories/order_repository.dart:33](../../lib/features/orders/repositories/order_repository.dart#L33) — `final String? Function() _currentUid;`
- [lib/features/orders/repositories/order_repository.dart:38](../../lib/features/orders/repositories/order_repository.dart#L38) — `_currentUid =`
- [lib/features/orders/repositories/order_repository.dart:43](../../lib/features/orders/repositories/order_repository.dart#L43) — `if (_currentUid() != uid) {`
- [lib/features/orders/repositories/order_repository.dart:99](../../lib/features/orders/repositories/order_repository.dart#L99) — `Future<List<String>> createOrdersFromCart({`
- [lib/features/orders/repositories/order_repository.dart:144](../../lib/features/orders/repositories/order_repository.dart#L144) — `final receiptRef = _firestore`
- [lib/features/orders/repositories/order_repository.dart:150](../../lib/features/orders/repositories/order_repository.dart#L150) — `final receipt = await tx.get(receiptRef);`
- [lib/features/orders/repositories/order_repository.dart:156](../../lib/features/orders/repositories/order_repository.dart#L156) — `final recorded = receipt.data()?['orderIds'];`
- [lib/features/orders/repositories/order_repository.dart:246](../../lib/features/orders/repositories/order_repository.dart#L246) — `if (entry.value.storeId?.isNotEmpty == true &&`
- [lib/features/orders/repositories/order_repository.dart:247](../../lib/features/orders/repositories/order_repository.dart#L247) — `entry.value.storeId != stores[item.sellerId]!.storeId) {`
- [lib/features/orders/repositories/order_repository.dart:257](../../lib/features/orders/repositories/order_repository.dart#L257) — `stockUpdates[entry.key] = stockAfterPurchase(entry.value, rows);`
- [lib/features/orders/repositories/order_repository.dart:327](../../lib/features/orders/repositories/order_repository.dart#L327) — `tx.set(receiptRef, {`
- [lib/features/orders/repositories/order_repository.dart:336](../../lib/features/orders/repositories/order_repository.dart#L336) — `Future<String> createOrderFromQuote({`
- [lib/features/orders/repositories/order_repository.dart:356](../../lib/features/orders/repositories/order_repository.dart#L356) — `if (current.buyerId != _currentUid() ||`
- [lib/features/orders/repositories/order_repository.dart:366](../../lib/features/orders/repositories/order_repository.dart#L366) — `doc.data()?['acceptedVersion'] != version.version) {`
- [lib/features/orders/repositories/order_repository.dart:393](../../lib/features/orders/repositories/order_repository.dart#L393) — `if (!productDoc.exists) throw StateError('Sản phẩm đã bị xóa.');`
- [lib/features/orders/repositories/order_repository.dart:396](../../lib/features/orders/repositories/order_repository.dart#L396) — `(product.storeId?.isNotEmpty == true &&`
- [lib/features/orders/repositories/order_repository.dart:397](../../lib/features/orders/repositories/order_repository.dart#L397) — `product.storeId != storeDoc.id) ||`
- [lib/features/orders/repositories/order_repository.dart:432](../../lib/features/orders/repositories/order_repository.dart#L432) — `final update = stockAfterPurchase(product, [line]);`
- [lib/features/orders/repositories/order_repository.dart:470](../../lib/features/orders/repositories/order_repository.dart#L470) — `'acceptedQuote': offer.toMap(),`
- [lib/features/orders/repositories/order_repository.dart:475](../../lib/features/orders/repositories/order_repository.dart#L475) — `'acceptedVersion': offer.version,`
- [lib/features/orders/repositories/order_repository.dart:482](../../lib/features/orders/repositories/order_repository.dart#L482) — `Future<void> updateOrderStatus({`
- [lib/features/orders/repositories/order_repository.dart:486](../../lib/features/orders/repositories/order_repository.dart#L486) — `final uid = _currentUid();`
- [lib/features/orders/repositories/order_repository.dart:516](../../lib/features/orders/repositories/order_repository.dart#L516) — `if (!productDoc.exists) {`
- [lib/features/orders/repositories/order_repository.dart:541](../../lib/features/orders/repositories/order_repository.dart#L541) — `restocks[productDoc.reference] = stockAfterPurchase(`

## lib/features/orders/models/order_policy.dart

- [lib/features/orders/models/order_policy.dart:28](../../lib/features/orders/models/order_policy.dart#L28) — `Map<String, dynamic> stockAfterPurchase(`
- [lib/features/orders/models/order_policy.dart:33](../../lib/features/orders/models/order_policy.dart#L33) — `if (product.variants.any((variant) => variant.variantId.isEmpty) ||`

## lib/features/quote_requests/repositories/quote_repository.dart

- [lib/features/quote_requests/repositories/quote_repository.dart:38](../../lib/features/quote_requests/repositories/quote_repository.dart#L38) — `final String? Function() _currentUid;`
- [lib/features/quote_requests/repositories/quote_repository.dart:45](../../lib/features/quote_requests/repositories/quote_repository.dart#L45) — `}) : _currentUid =`
- [lib/features/quote_requests/repositories/quote_repository.dart:48](../../lib/features/quote_requests/repositories/quote_repository.dart#L48) — `Future<List<DocumentReference<Map<String, dynamic>>>> _sellerStores(`
- [lib/features/quote_requests/repositories/quote_repository.dart:99](../../lib/features/quote_requests/repositories/quote_repository.dart#L99) — `if (_currentUid() != buyerId || buyerId == product.sellerId) {`
- [lib/features/quote_requests/repositories/quote_repository.dart:125](../../lib/features/quote_requests/repositories/quote_repository.dart#L125) — `final stores = await _sellerStores(live.sellerId);`
- [lib/features/quote_requests/repositories/quote_repository.dart:172](../../lib/features/quote_requests/repositories/quote_repository.dart#L172) — `Future<void> submitQuoteOffer({`
- [lib/features/quote_requests/repositories/quote_repository.dart:187](../../lib/features/quote_requests/repositories/quote_repository.dart#L187) — `if (current.sellerId != _currentUid() ||`
- [lib/features/quote_requests/repositories/quote_repository.dart:192](../../lib/features/quote_requests/repositories/quote_repository.dart#L192) — `final stores = await _sellerStores(current.sellerId);`
- [lib/features/quote_requests/repositories/quote_repository.dart:200](../../lib/features/quote_requests/repositories/quote_repository.dart#L200) — `store.ownerId != _currentUid() ||`
- [lib/features/quote_requests/repositories/quote_repository.dart:201](../../lib/features/quote_requests/repositories/quote_repository.dart#L201) — `!productDoc.exists) {`
- [lib/features/quote_requests/repositories/quote_repository.dart:210](../../lib/features/quote_requests/repositories/quote_repository.dart#L210) — `(product.storeId?.isNotEmpty == true &&`
- [lib/features/quote_requests/repositories/quote_repository.dart:211](../../lib/features/quote_requests/repositories/quote_repository.dart#L211) — `product.storeId != storeDoc.id)) {`
- [lib/features/quote_requests/repositories/quote_repository.dart:279](../../lib/features/quote_requests/repositories/quote_repository.dart#L279) — `if (expectedVersion == null || version.version != expectedVersion) {`
- [lib/features/quote_requests/repositories/quote_repository.dart:283](../../lib/features/quote_requests/repositories/quote_repository.dart#L283) — `final orderId = await _orderRepository.createOrderFromQuote(`
- [lib/features/quote_requests/repositories/quote_repository.dart:299](../../lib/features/quote_requests/repositories/quote_repository.dart#L299) — `final sender = _currentUid();`

## lib/features/quote_requests/models/quote_model.dart


## lib/features/products/repositories/product_repository.dart

- [lib/features/products/repositories/product_repository.dart:120](../../lib/features/products/repositories/product_repository.dart#L120) — `final String? Function() _currentUid;`
- [lib/features/products/repositories/product_repository.dart:128](../../lib/features/products/repositories/product_repository.dart#L128) — `_currentUid =`
- [lib/features/products/repositories/product_repository.dart:243](../../lib/features/products/repositories/product_repository.dart#L243) — `Future<String> saveProduct(`
- [lib/features/products/repositories/product_repository.dart:245](../../lib/features/products/repositories/product_repository.dart#L245) — `ProductModel? expectedProduct,`
- [lib/features/products/repositories/product_repository.dart:247](../../lib/features/products/repositories/product_repository.dart#L247) — `final uid = _currentUid();`
- [lib/features/products/repositories/product_repository.dart:275](../../lib/features/products/repositories/product_repository.dart#L275) — `variant.variantId.isEmpty ||`
- [lib/features/products/repositories/product_repository.dart:311](../../lib/features/products/repositories/product_repository.dart#L311) — `if (expectedProduct == null ||`
- [lib/features/products/repositories/product_repository.dart:312](../../lib/features/products/repositories/product_repository.dart#L312) — `expectedProduct.id != live.id ||`
- [lib/features/products/repositories/product_repository.dart:313](../../lib/features/products/repositories/product_repository.dart#L313) — `expectedProduct.stock != live.stock ||`
- [lib/features/products/repositories/product_repository.dart:315](../../lib/features/products/repositories/product_repository.dart#L315) — `{for (final v in expectedProduct.variants) v.variantId: v.stock},`

## lib/features/products/layouts/edit_product_screen.dart

- [lib/features/products/layouts/edit_product_screen.dart:492](../../lib/features/products/layouts/edit_product_screen.dart#L492) — `.saveProduct(product, expectedProduct: _originalProduct);`

## test/transaction_integrity_test.dart

- [test/transaction_integrity_test.dart:50](../../test/transaction_integrity_test.dart#L50) — `repo.createOrderFromQuote(`
- [test/transaction_integrity_test.dart:59](../../test/transaction_integrity_test.dart#L59) — `test('A seller cannot buy their own $kind listing', () async {`
- [test/transaction_integrity_test.dart:69](../../test/transaction_integrity_test.dart#L69) — `repo.createOrdersFromCart(`
- [test/transaction_integrity_test.dart:88](../../test/transaction_integrity_test.dart#L88) — `test('Accept requires the version actually reviewed by the buyer', () async {`
- [test/transaction_integrity_test.dart:111](../../test/transaction_integrity_test.dart#L111) — `test(`
- [test/transaction_integrity_test.dart:123](../../test/transaction_integrity_test.dart#L123) — `final result = repo.submitQuoteOffer(`
- [test/transaction_integrity_test.dart:144](../../test/transaction_integrity_test.dart#L144) — `test(`
- [test/transaction_integrity_test.dart:163](../../test/transaction_integrity_test.dart#L163) — `).saveProduct(original, expectedProduct: original),`
- [test/transaction_integrity_test.dart:172](../../test/transaction_integrity_test.dart#L172) — `test(`
- [test/transaction_integrity_test.dart:191](../../test/transaction_integrity_test.dart#L191) — `test(`
- [test/transaction_integrity_test.dart:208](../../test/transaction_integrity_test.dart#L208) — `test(`
- [test/transaction_integrity_test.dart:220](../../test/transaction_integrity_test.dart#L220) — `test(`
- [test/transaction_integrity_test.dart:235](../../test/transaction_integrity_test.dart#L235) — `test('Product cannot transact against an unrelated store ID', () async {`
- [test/transaction_integrity_test.dart:248](../../test/transaction_integrity_test.dart#L248) — `test(`
- [test/transaction_integrity_test.dart:265](../../test/transaction_integrity_test.dart#L265) — `repo.updateOrderStatus(orderId: id, newStatus: 'cancelled'),`
- [test/transaction_integrity_test.dart:274](../../test/transaction_integrity_test.dart#L274) — `test('Inventory refuses ambiguous/corrupt variant schema: $issue', () {`
- [test/transaction_integrity_test.dart:290](../../test/transaction_integrity_test.dart#L290) — `() => stockAfterPurchase(product, [`
- [test/transaction_integrity_test.dart:297](../../test/transaction_integrity_test.dart#L297) — `test(`
- [test/transaction_integrity_test.dart:307](../../test/transaction_integrity_test.dart#L307) — `db.documents['orders/$id']!['acceptedQuote'],`
- [test/transaction_integrity_test.dart:319](../../test/transaction_integrity_test.dart#L319) — `test('Quote rejects $issue and never deducts inventory twice', () async {`
- [test/transaction_integrity_test.dart:334](../../test/transaction_integrity_test.dart#L334) — `db.documents['quote_requests/q']!['acceptedVersion'] = 1;`
- [test/transaction_integrity_test.dart:353](../../test/transaction_integrity_test.dart#L353) — `test('Offer submission rechecks store owner and product: $issue', () async {`
- [test/transaction_integrity_test.dart:372](../../test/transaction_integrity_test.dart#L372) — `repo.submitQuoteOffer(`

## test/support/memory_firestore.dart


