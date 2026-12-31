// Test-only browser entrypoint: real Flutter repositories and Emulator I/O.
// Never use this target with a production project or without emulator defines.
import 'dart:convert';
import 'dart:js_interop';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:toptop_flutter/main.dart' as app;
import 'package:toptop_flutter/core/router/app_router.dart';
import 'package:toptop_flutter/core/services/application_api.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/delivery/repositories/delivery_repository.dart';
import 'package:toptop_flutter/features/delivery/models/delivery_address_model.dart';
import 'package:toptop_flutter/features/delivery/models/shipping_configuration.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'package:toptop_flutter/features/cart/models/cart_model.dart';
import 'package:toptop_flutter/features/cart/repositories/cart_repository.dart';
import 'package:toptop_flutter/features/orders/repositories/order_repository.dart';
import 'package:toptop_flutter/features/chat/repositories/chat_repository.dart';
import 'package:toptop_flutter/features/chat/repositories/group_chat_repository.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';
import 'package:toptop_flutter/features/video_feed/repositories/video_repository.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/features/comments/models/comment_model.dart';
import 'package:toptop_flutter/features/comments/repositories/comment_repository.dart';
import 'package:toptop_flutter/features/saved_techniques/repositories/saved_techniques_repository.dart';

@JS('vifarmQA')
external set qaBridge(JSFunction function);

ProviderContainer container() {
  Element? scope;
  void walk(Element element) {
    if (element.widget is ConsumerStatefulWidget && scope == null) scope = element;
    if (scope == null) element.visitChildElements(walk);
  }
  WidgetsBinding.instance.rootElement!.visitChildElements(walk);
  return ProviderScope.containerOf(scope!, listen: false);
}

Future<Map<String, dynamic>> command(String name, Map<String, dynamic> args) async {
  if (Firebase.app().options.projectId != 'demo-vifarm-recovery') throw StateError('QA project guard');
  final db = FirebaseFirestore.instance, rt = FirebaseDatabase.instance;
  final auth = FirebaseAuth.instance;
  if (name == 'login') {
    final role = args['role'] as String;
    if (!['buyer', 'seller', 'outsider', 'admin'].contains(role)) throw StateError('QA identity guard');
    await auth.signInWithEmailAndPassword(email: 'qa-$role@emulator.invalid', password: 'emulator-only-password');
    for (var i = 0; i < 100; i++) {
      if (container().read(currentUserProvider)?.uid == auth.currentUser!.uid) return {'signedIn': true, 'role': role};
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    throw StateError('UI session did not restore');
  }
  if (name == 'logout') { await auth.signOut(); return {'signedOut': true}; }
  if (name == 'session') return {'signedIn': auth.currentUser != null};
  final uid = auth.currentUser?.uid;
  if (uid == null || !uid.startsWith('qa_')) throw StateError('QA session guard');
  final orders = OrderRepository(firestore: db);
  final chat = ChatRepository(firestore: db, database: rt);
  switch (name) {
    case 'admin':
      return ApplicationApi().get('/v1/admin/session');
    case 'route':
      container().read(routerProvider).go(args['path'] as String);
      return {'route': args['path']};
    case 'shipping':
      final config = ShippingConfiguration.fromMap(Map<String, dynamic>.from(args));
      await DeliveryRepository(firestore: db).saveShipping('qa-store', config, expectedRevision: config.revision - 1);
      return {'revision': (await DeliveryRepository(firestore: db).shippingForSeller(uid)).revision};
    case 'product':
      final product = ProductModel.fromMap({'id': '', 'sellerId': uid, 'storeId': 'qa-store',
        'sellerName': 'QA Farm', 'name': 'QA Fruit', 'category': 'fruit', 'unit': 'kg',
        'saleType': 'fixed_price', 'listedPrice': 50000, 'stock': 10, 'minOrderQuantity': 1,
        'quantityStep': 1, 'isDecimalAllowed': false, 'status': 'active', 'images': [],
        'createdAt': DateTime.now().millisecondsSinceEpoch});
      final id = await ProductRepository(firestore: db).saveProduct(product);
      return {'productId': id};
    case 'cart':
      final p = (await db.doc('products/${args['productId']}').get()).data()!;
      final item = CartItemModel(cartItemId: args['productId'], productId: args['productId'],
        sellerId: p['sellerId'], sellerName: 'QA Farm', productName: p['name'],
        saleType: p['saleType'], unitPrice: p['listedPrice'], quantity: 2, isValidated: true);
      await FirestoreCartRepository(firestore: db, uid: uid).edit((_, _) async => [item]);
      final at = DateTime.now().millisecondsSinceEpoch;
      await DeliveryRepository(firestore: db).saveAddress(DeliveryAddressModel(id: 'qa-address', userId: uid,
        recipientName: 'QA Buyer', phone: '0900000000', province: 'QA Province', district: 'QA District',
        ward: 'QA Ward', detailAddress: 'QA Address', isDefault: true, createdAt: at, updatedAt: at));
      return {'cartItems': (await FirestoreCartRepository(firestore: db, uid: uid).load()).length};
    case 'checkout':
      final rows = await FirestoreCartRepository(firestore: db, uid: uid).load();
      final groups = [CartGroupModel(sellerId: 'qa_seller', sellerName: 'QA Farm', items: rows)];
      final methods = {'qa_seller': 'seller_delivery'};
      final quote = await orders.previewOrdersFromCart(checkoutId: 'qa-checkout', contactPhone: '0900000000',
        deliveryAddress: 'QA Address', deliveryAddressSnapshot: {'province': 'QA Province'},
        cartGroups: groups, selectedShippingMethods: methods);
      Future<List<String>> place() => orders.createOrdersFromCart(buyerId: uid, buyerName: 'QA Buyer',
        checkoutId: 'qa-checkout', checkoutQuoteId: quote['checkoutQuoteId'], contactPhone: '0900000000',
        deliveryAddress: 'QA Address', deliveryAddressSnapshot: {'province': 'QA Province'},
        cartGroups: groups, selectedShippingMethods: methods);
      final first = await place(), retry = await place();
      if (jsonEncode(first) != jsonEncode(retry)) throw StateError('Duplicate order');
      return {'orderIds': first, 'total': quote['grandTotal'], 'shippingFee': quote['shippingFee'], 'idempotent': true};
    case 'orderStatus':
      await orders.updateOrderStatus(orderId: args['orderId'], newStatus: args['status']);
      return {'status': (await db.doc('orders/${args['orderId']}').get()).data()?['status']};
    case 'chat':
      await chat.sendMessage(senderId: uid, receiverId: args['peer'], message: 'QA message');
      return {'sent': true};
    case 'inbox':
      return {'direct': (await chat.watchChatList(uid).first).length, 'groups': (await chat.watchGroupChats(uid).first).length};
    case 'notifications':
      final rows = await chat.watchNotifications(uid).first;
      if (args['markRead'] == true) for (final n in rows) { await chat.markNotificationRead(uid, n.notificationId); }
      return {'count': rows.length, 'unread': rows.where((n) => !n.isRead).length};
    case 'social':
      final videos = VideoRepository(firestore: db, database: rt);
      await videos.toggleLike(videoId: 'qa-video', authorId: 'qa_seller', currentUid: uid, isLiked: true, currentUsername: 'QA Buyer');
      await ProfileRepository(firestore: db, database: rt).followUser(currentUid: uid, targetUid: 'qa_seller', currentUsername: 'QA Buyer');
      await CommentRepository(firestore: db, database: rt).postComment(comment: CommentModel(commentId: 'qa-comment', videoId: 'qa-video', authorId: uid, content: 'QA comment'), authorVideoId: 'qa_seller', currentUsername: 'QA Buyer');
      await SavedTechniquesRepository(firestore: db).toggleSaveTechnique(userId: uid,
        video: VideoModel.fromMap((await db.doc('videos/qa-video').get()).data()!, 'qa-video'));
      return {'liked': true, 'followed': true, 'commented': true};
    case 'persistence':
      return {'saved': (await db.doc('users/$uid/saved_techniques/qa-video').get()).exists,
        'liked': (await db.doc('likes/qa-video').get()).data()?[uid] == true,
        'following': (await db.doc('profiles/$uid/following/qa_seller').get()).exists};
    case 'group':
      final group = db.collection('chats').doc('qa-group');
      if (args['create'] == true) await group.set({'createdBy': uid, 'isGroup': true,
        'groupName': 'QA Group', 'memberIds': ['qa_buyer', 'qa_seller'], 'closed': false});
      await GroupChatRepository(db).send(groupId: group.id, senderId: uid, text: 'QA group message');
      if (args['create'] == true) {
        await GroupChatRepository(db).changeMembers(group.id, ['qa_outsider'], add: true);
        await GroupChatRepository(db).changeMembers(group.id, ['qa_outsider'], add: false);
      }
      await chat.sendVideoShare(senderId: uid, receiverId: group.id, videoId: 'qa-video', isGroup: true);
      return {'group': true, 'videoShared': true};
    default: throw StateError('Unknown QA command');
  }
}

Future<void> main() async {
  if (!const bool.fromEnvironment('USE_FIREBASE_EMULATORS')) throw StateError('Emulator opt-in required');
  await app.main();
  qaBridge = ((JSString name, JSString payload) => (() async {
    try { return jsonEncode(await command(name.toDart, Map<String, dynamic>.from(jsonDecode(payload.toDart)))).toJS; }
    catch (e) { return jsonEncode({'error': e.runtimeType.toString(), 'message': e.toString()}).toJS; }
  })().toJS).toJS;
}
