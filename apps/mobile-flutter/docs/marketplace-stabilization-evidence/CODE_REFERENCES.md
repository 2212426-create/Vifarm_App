# Code references — source hiện tại

Dòng hiện tại của working tree; không phải stack trace trước sửa.

## lib/features/cart/layouts/cart_screen.dart

- [lib/features/cart/layouts/cart_screen.dart:14](../../lib/features/cart/layouts/cart_screen.dart#L14) — `class CartScreen extends ConsumerWidget {`
- [lib/features/cart/layouts/cart_screen.dart:64](../../lib/features/cart/layouts/cart_screen.dart#L64) — `leading: BackButton(`
- [lib/features/cart/layouts/cart_screen.dart:102](../../lib/features/cart/layouts/cart_screen.dart#L102) — `Expanded(`
- [lib/features/cart/layouts/cart_screen.dart:173](../../lib/features/cart/layouts/cart_screen.dart#L173) — `Expanded(`
- [lib/features/cart/layouts/cart_screen.dart:224](../../lib/features/cart/layouts/cart_screen.dart#L224) — `Expanded(`
- [lib/features/cart/layouts/cart_screen.dart:297](../../lib/features/cart/layouts/cart_screen.dart#L297) — `Expanded(`
- [lib/features/cart/layouts/cart_screen.dart:369](../../lib/features/cart/layouts/cart_screen.dart#L369) — `Expanded(`
- [lib/features/cart/layouts/cart_screen.dart:385](../../lib/features/cart/layouts/cart_screen.dart#L385) — `Expanded(`

## lib/features/cart/models/cart_model.dart

- [lib/features/cart/models/cart_model.dart:4](../../lib/features/cart/models/cart_model.dart#L4) — `class CartItemModel {`
- [lib/features/cart/models/cart_model.dart:180](../../lib/features/cart/models/cart_model.dart#L180) — `class CartGroupModel {`

## lib/features/cart/models/cart_validation.dart

- [quantityIssue:12](../../lib/features/cart/models/cart_validation.dart#L12) — min/step/stock validation.
- [validateCartItem:35](../../lib/features/cart/models/cart_validation.dart#L35) — canonical availability/price/variant validation.

## lib/features/cart/providers/cart_provider.dart

- [lib/features/cart/providers/cart_provider.dart:47](../../lib/features/cart/providers/cart_provider.dart#L47) — `class CartStatus {`
- [lib/features/cart/providers/cart_provider.dart:54](../../lib/features/cart/providers/cart_provider.dart#L54) — `class CartNotifier extends StateNotifier<List<CartItemModel>> {`

## lib/features/cart/repositories/cart_repository.dart

- [lib/features/cart/repositories/cart_repository.dart:15](../../lib/features/cart/repositories/cart_repository.dart#L15) — `abstract class CartRepository {`
- [lib/features/cart/repositories/cart_repository.dart:23](../../lib/features/cart/repositories/cart_repository.dart#L23) — `class FirestoreCartRepository implements CartRepository {`
- [lib/features/cart/repositories/cart_repository.dart:84](../../lib/features/cart/repositories/cart_repository.dart#L84) — `final next = await firestore.runTransaction((tx) async {`

## lib/features/orders/repositories/order_repository.dart

- [lib/features/orders/repositories/order_repository.dart:30](../../lib/features/orders/repositories/order_repository.dart#L30) — `class OrderRepository {`
- [lib/features/orders/repositories/order_repository.dart:99](../../lib/features/orders/repositories/order_repository.dart#L99) — `Future<List<String>> createOrdersFromCart({`
- [lib/features/orders/repositories/order_repository.dart:140](../../lib/features/orders/repositories/order_repository.dart#L140) — `return _firestore.runTransaction((tx) async {`
- [lib/features/orders/repositories/order_repository.dart:229](../../lib/features/orders/repositories/order_repository.dart#L229) — `stockUpdates[entry.key] = stockAfterPurchase(entry.value, rows);`
- [lib/features/orders/repositories/order_repository.dart:303](../../lib/features/orders/repositories/order_repository.dart#L303) — `Future<String> createOrderFromQuote({`
- [lib/features/orders/repositories/order_repository.dart:316](../../lib/features/orders/repositories/order_repository.dart#L316) — `return _firestore.runTransaction((tx) async {`
- [lib/features/orders/repositories/order_repository.dart:380](../../lib/features/orders/repositories/order_repository.dart#L380) — `final update = stockAfterPurchase(product, [line]);`
- [lib/features/orders/repositories/order_repository.dart:426](../../lib/features/orders/repositories/order_repository.dart#L426) — `Future<void> updateOrderStatus({`
- [lib/features/orders/repositories/order_repository.dart:433](../../lib/features/orders/repositories/order_repository.dart#L433) — `await _firestore.runTransaction((tx) async {`
- [lib/features/orders/repositories/order_repository.dart:478](../../lib/features/orders/repositories/order_repository.dart#L478) — `restocks[productDoc.reference] = stockAfterPurchase(`

## lib/features/orders/models/order_policy.dart

- [lib/features/orders/models/order_policy.dart:28](../../lib/features/orders/models/order_policy.dart#L28) — `Map<String, dynamic> stockAfterPurchase(`

## lib/features/orders/layouts/checkout_screen.dart

- [lib/features/orders/layouts/checkout_screen.dart:9](../../lib/features/orders/layouts/checkout_screen.dart#L9) — `class CheckoutScreen extends ConsumerStatefulWidget {`
- [lib/features/orders/layouts/checkout_screen.dart:15](../../lib/features/orders/layouts/checkout_screen.dart#L15) — `class _CheckoutScreenState extends ConsumerState<CheckoutScreen> {`
- [lib/features/orders/layouts/checkout_screen.dart:45](../../lib/features/orders/layouts/checkout_screen.dart#L45) — `final ids = await repo.createOrdersFromCart(`
- [lib/features/orders/layouts/checkout_screen.dart:99](../../lib/features/orders/layouts/checkout_screen.dart#L99) — `leading: BackButton(`
- [lib/features/orders/layouts/checkout_screen.dart:108](../../lib/features/orders/layouts/checkout_screen.dart#L108) — `Expanded(`
- [lib/features/orders/layouts/checkout_screen.dart:159](../../lib/features/orders/layouts/checkout_screen.dart#L159) — `Expanded(`
- [lib/features/orders/layouts/checkout_screen.dart:190](../../lib/features/orders/layouts/checkout_screen.dart#L190) — `Expanded(`
- [lib/features/orders/layouts/checkout_screen.dart:204](../../lib/features/orders/layouts/checkout_screen.dart#L204) — `Expanded(`

## lib/features/quote_requests/repositories/quote_repository.dart

- [lib/features/quote_requests/repositories/quote_repository.dart:33](../../lib/features/quote_requests/repositories/quote_repository.dart#L33) — `class QuoteRepository {`
- [lib/features/quote_requests/repositories/quote_repository.dart:155](../../lib/features/quote_requests/repositories/quote_repository.dart#L155) — `final quote = await _firestore.runTransaction((tx) async {`
- [lib/features/quote_requests/repositories/quote_repository.dart:212](../../lib/features/quote_requests/repositories/quote_repository.dart#L212) — `final orderId = await _orderRepository.createOrderFromQuote(`

## lib/features/quote_requests/widgets/quote_card_widget.dart

- [lib/features/quote_requests/widgets/quote_card_widget.dart:11](../../lib/features/quote_requests/widgets/quote_card_widget.dart#L11) — `class QuoteCardWidget extends ConsumerStatefulWidget {`
- [lib/features/quote_requests/widgets/quote_card_widget.dart:20](../../lib/features/quote_requests/widgets/quote_card_widget.dart#L20) — `class _QuoteCardWidgetState extends ConsumerState<QuoteCardWidget> {`
- [lib/features/quote_requests/widgets/quote_card_widget.dart:49](../../lib/features/quote_requests/widgets/quote_card_widget.dart#L49) — `return SingleChildScrollView(`
- [lib/features/quote_requests/widgets/quote_card_widget.dart:170](../../lib/features/quote_requests/widgets/quote_card_widget.dart#L170) — `return SingleChildScrollView(`
- [lib/features/quote_requests/widgets/quote_card_widget.dart:325](../../lib/features/quote_requests/widgets/quote_card_widget.dart#L325) — `Expanded(`
- [lib/features/quote_requests/widgets/quote_card_widget.dart:415](../../lib/features/quote_requests/widgets/quote_card_widget.dart#L415) — `Expanded(`
- [lib/features/quote_requests/widgets/quote_card_widget.dart:430](../../lib/features/quote_requests/widgets/quote_card_widget.dart#L430) — `Expanded(`

## lib/features/products/repositories/product_repository.dart

- [lib/features/products/repositories/product_repository.dart:46](../../lib/features/products/repositories/product_repository.dart#L46) — `class ProductRepository {`
- [lib/features/products/repositories/product_repository.dart:287](../../lib/features/products/repositories/product_repository.dart#L287) — `await _firestore.runTransaction((tx) async {`
- [lib/features/products/repositories/product_repository.dart:323](../../lib/features/products/repositories/product_repository.dart#L323) — `await _firestore.runTransaction((tx) async {`

## lib/features/products/layouts/edit_product_screen.dart

- [lib/features/products/layouts/edit_product_screen.dart:13](../../lib/features/products/layouts/edit_product_screen.dart#L13) — `class EditProductScreen extends ConsumerStatefulWidget {`
- [lib/features/products/layouts/edit_product_screen.dart:22](../../lib/features/products/layouts/edit_product_screen.dart#L22) — `class _EditProductScreenState extends ConsumerState<EditProductScreen> {`
- [lib/features/products/layouts/edit_product_screen.dart:383](../../lib/features/products/layouts/edit_product_screen.dart#L383) — `Expanded(`
- [lib/features/products/layouts/edit_product_screen.dart:533](../../lib/features/products/layouts/edit_product_screen.dart#L533) — `body: SingleChildScrollView(`
- [lib/features/products/layouts/edit_product_screen.dart:675](../../lib/features/products/layouts/edit_product_screen.dart#L675) — `Expanded(`
- [lib/features/products/layouts/edit_product_screen.dart:683](../../lib/features/products/layouts/edit_product_screen.dart#L683) — `Expanded(`
- [lib/features/products/layouts/edit_product_screen.dart:697](../../lib/features/products/layouts/edit_product_screen.dart#L697) — `Expanded(`
- [lib/features/products/layouts/edit_product_screen.dart:714](../../lib/features/products/layouts/edit_product_screen.dart#L714) — `Expanded(`
- [lib/features/products/layouts/edit_product_screen.dart:734](../../lib/features/products/layouts/edit_product_screen.dart#L734) — `Expanded(`
- [lib/features/products/layouts/edit_product_screen.dart:754](../../lib/features/products/layouts/edit_product_screen.dart#L754) — `Expanded(`
- [lib/features/products/layouts/edit_product_screen.dart:781](../../lib/features/products/layouts/edit_product_screen.dart#L781) — `Expanded(`
- [lib/features/products/layouts/edit_product_screen.dart:792](../../lib/features/products/layouts/edit_product_screen.dart#L792) — `Expanded(`

## lib/features/store/repositories/store_repository.dart

- [lib/features/store/repositories/store_repository.dart:40](../../lib/features/store/repositories/store_repository.dart#L40) — `class StoreRepository {`
- [lib/features/store/repositories/store_repository.dart:158](../../lib/features/store/repositories/store_repository.dart#L158) — `Future<String> saveStoreDraft(StoreModel store) async {`
- [lib/features/store/repositories/store_repository.dart:181](../../lib/features/store/repositories/store_repository.dart#L181) — `await _firestore.runTransaction((tx) async {`
- [lib/features/store/repositories/store_repository.dart:213](../../lib/features/store/repositories/store_repository.dart#L213) — `Future<String> submitStoreRegistration(StoreModel store) async {`
- [lib/features/store/repositories/store_repository.dart:236](../../lib/features/store/repositories/store_repository.dart#L236) — `await _firestore.runTransaction((transaction) async {`
- [lib/features/store/repositories/store_repository.dart:314](../../lib/features/store/repositories/store_repository.dart#L314) — `await _firestore.runTransaction((tx) async {`

## lib/features/video_feed/widgets/video_player_widget.dart

- [lib/features/video_feed/widgets/video_player_widget.dart:15](../../lib/features/video_feed/widgets/video_player_widget.dart#L15) — `class FloatingHeart {`
- [lib/features/video_feed/widgets/video_player_widget.dart:29](../../lib/features/video_feed/widgets/video_player_widget.dart#L29) — `class VideoPlayerWidget extends ConsumerStatefulWidget {`
- [lib/features/video_feed/widgets/video_player_widget.dart:45](../../lib/features/video_feed/widgets/video_player_widget.dart#L45) — `class _VideoPlayerWidgetState extends ConsumerState<VideoPlayerWidget>`
- [lib/features/video_feed/widgets/video_player_widget.dart:351](../../lib/features/video_feed/widgets/video_player_widget.dart#L351) — `: ValueListenableBuilder<VideoPlayerValue>(`

## lib/features/video_feed/widgets/video_playback_overlay.dart

- [lib/features/video_feed/widgets/video_playback_overlay.dart:6](../../lib/features/video_feed/widgets/video_playback_overlay.dart#L6) — `class VideoPlaybackOverlay extends StatelessWidget {`

## lib/features/video_feed/widgets/feed_author_avatar.dart

- [lib/features/video_feed/widgets/feed_author_avatar.dart:13](../../lib/features/video_feed/widgets/feed_author_avatar.dart#L13) — `class FeedAuthorAvatar extends ConsumerStatefulWidget {`
- [lib/features/video_feed/widgets/feed_author_avatar.dart:20](../../lib/features/video_feed/widgets/feed_author_avatar.dart#L20) — `class _FeedAuthorAvatarState extends ConsumerState<FeedAuthorAvatar> {`
- [lib/features/video_feed/widgets/feed_author_avatar.dart:83](../../lib/features/video_feed/widgets/feed_author_avatar.dart#L83) — `builder: (context, progress, child) => CustomPaint(`
- [lib/features/video_feed/widgets/feed_author_avatar.dart:211](../../lib/features/video_feed/widgets/feed_author_avatar.dart#L211) — `class FollowRingPainter extends CustomPainter {`

## lib/features/video_feed/widgets/video_action_bar.dart

- [lib/features/video_feed/widgets/video_action_bar.dart:18](../../lib/features/video_feed/widgets/video_action_bar.dart#L18) — `class VideoActionBar extends ConsumerWidget {`

