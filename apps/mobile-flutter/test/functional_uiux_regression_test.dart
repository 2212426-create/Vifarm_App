import 'package:toptop_flutter/features/store/repositories/store_repository.dart';
import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/media/media_thumbnail.dart';
import 'package:toptop_flutter/core/utils/text_utils.dart';
import 'package:toptop_flutter/core/theme/app_theme.dart';
import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';
import 'package:toptop_flutter/features/chat/widgets/video_share_card.dart';
import 'package:toptop_flutter/features/chat/models/chat_read_state.dart';
import 'package:toptop_flutter/features/products/layouts/product_detail_screen.dart';
import 'package:toptop_flutter/features/products/models/product_model.dart';
import 'package:toptop_flutter/features/products/repositories/product_repository.dart';
import 'package:toptop_flutter/features/video_feed/models/video_access.dart';
import 'package:toptop_flutter/features/video_feed/models/video_model.dart';

ProductModel product([Map<String, dynamic> overrides = const {}]) =>
    ProductModel.fromMap({
      'name': 'Dâu sấy',
      'description': 'Dâu sấy Đà Lạt',
      'sellerId': 'seller',
      'category': 'Trái cây',
      'region': 'Lâm Đồng',
      'listedPrice': 120000,
      'stock': 10,
      'createdAt': 100,
      ...overrides,
    }, 'firestore-product');

Future<void> showProduct(
  WidgetTester tester,
  Stream<ProductModel?> stream, {
  Brightness brightness = Brightness.light,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentUserProvider.overrideWithValue(null),
        userStoreStreamProvider.overrideWith((ref, id) => Stream.value(null)),
        productDetailStreamProvider.overrideWith((ref, id) => stream),
      ],
      child: MaterialApp(
        theme: brightness == Brightness.dark
            ? AppTheme.darkTheme
            : AppTheme.lightTheme,
        home: const ProductDetailScreen(productId: 'firestore-product'),
      ),
    ),
  );
  await tester.pump();
  await tester.pump();
}

void main() {
  test(
    'A new arrival stays unread when an older message snapshot is marked seen',
    () {
      expect(
        readPreviewForMessages({'messageId': 'new', 'isRead': false}, {'old'}),
        isNull,
      );
      expect(readPreviewForMessages(null, {'old'}), isNull);
    },
  );
  test('Marking the latest viewed message read preserves the pinned state', () {
    final original = {'messageId': 'latest', 'isRead': false, 'isPinned': true};
    final read = readPreviewForMessages(original, {'latest'});
    expect(read?['isRead'], isTrue);
    expect(read?['isPinned'], isTrue);
    expect(original['isRead'], isFalse);
  });
  test(
    'Legacy numbers and Firestore timestamps do not throw or change price meaning',
    () {
      final value = product({
        'listedPrice': '120000',
        'referencePrice': '80000',
        'stock': '5',
        'createdAt': Timestamp.fromMillisecondsSinceEpoch(1234),
        'variants': [
          {'variantId': 'bag', 'name': 'Túi', 'price': '120000', 'stock': '3'},
        ],
        'minOrderQuantity': -1,
        'quantityStep': 0,
      });
      expect(value.listedPrice, 120000);
      expect(value.referencePrice, 80000);
      expect(value.createdAt, 1234);
      expect(value.variants.single.stock, 3);
      expect(value.quantityStep, 1);
      expect(value.minOrderQuantity, 1);
      expect(
        value.storeId,
        isNull,
      ); // A seller UID is not evidence of a store ID.
    },
  );
  test(
    'Malformed legacy variant/list fields leave the rest of the product readable',
    () {
      final value = product({
        'variants': 'invalid',
        'fulfillmentTypes': 12,
        'images': null,
      });
      expect(value.name, 'Dâu sấy');
      expect(value.variants, isEmpty);
      expect(value.images, isEmpty);
    },
  );
  test(
    'Video identity uses document ID even when payload contains Cloudinary public ID',
    () {
      final value = VideoModel.fromMap({
        'videoId': 'cloudinary_public_id',
        'videoUri': 'https://res.cloudinary.com/demo/video/upload/v1/farm.mp4',
      }, 'doc-id');
      expect(value.videoId, 'doc-id');
      expect(
        value.thumbnailUri,
        contains('/so_0,f_jpg,q_auto:good,w_480,c_limit/'),
      );
      expect(
        value.copyWith(description: 'Updated').thumbnailUri,
        value.thumbnailUri,
      );
    },
  );
  test(
    'Thumbnail derives from actual Cloudinary source; unrelated and local URLs are rejected',
    () {
      expect(cloudinaryVideoThumbnail('file:///tmp/video.mp4'), isEmpty);
      expect(
        cloudinaryVideoThumbnail('https://example.com/video.mp4'),
        isEmpty,
      );
      expect(
        cloudinaryVideoThumbnail(
          'https://res.cloudinary.com/demo/video/upload/v1/folder/farm.mp4',
        ),
        'https://res.cloudinary.com/demo/video/upload/so_0,f_jpg,q_auto:good,w_480,c_limit/v1/folder/farm.jpg',
      );
    },
  );
  test(
    'Private, moderated, unknown and deleted videos cannot leak shared thumbnails',
    () {
      const public = {
        'authorId': 'owner',
        'status': 'active',
        'isPublic': true,
        'moderationStatus': 'approved',
      };
      expect(videoAccess(public, 'other'), VideoAccess.allowed);
      expect(
        videoAccess({...public, 'isPublic': false}, 'other'),
        VideoAccess.private,
      );
      expect(
        videoAccess({...public, 'isPublic': false}, 'owner'),
        VideoAccess.allowed,
      );
      expect(
        videoAccess({...public, 'moderationStatus': 'pending'}, 'owner'),
        VideoAccess.moderated,
      );
      expect(
        videoAccess({...public, 'status': 'deleted'}, 'owner'),
        VideoAccess.deleted,
      );
      expect(videoAccess({}, null), isNot(VideoAccess.allowed));
    },
  );
  test(
    'Search indexes match accented and unaccented Vietnamese without scanning data',
    () {
      final index = TextUtils.searchPrefixes(['Dâu sấy Đà Lạt', 'Lâm Đồng']);
      expect(index, contains(TextUtils.removeDiacritics('Dâu sấy')));
      expect(index, contains('dau say'));
      expect(index, contains('lam dong'));
      expect(index.toSet().length, index.length);
      expect(
        TextUtils.searchPrefixes(
          List.filled(100, 'abcdefghijklmnopqrstuvwxyz' * 10),
        ).length,
        lessThanOrEqualTo(512),
      );
    },
  );
  for (final brightness in Brightness.values) {
    testWidgets(
      'Product without images has content at 320px in ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await showProduct(
          tester,
          Stream.value(product()),
          brightness: brightness,
        );
        expect(find.text('Dâu sấy'), findsWidgets);
        expect(find.text('120.000đ'), findsOneWidget);
        expect(find.text('Thêm vào giỏ'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
  testWidgets('Product loading, error with retry, and not found are explicit', (
    tester,
  ) async {
    final controller = StreamController<ProductModel?>.broadcast();
    await showProduct(tester, controller.stream);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    controller.addError(StateError('network'));
    await tester.pump();
    expect(find.text('Thử lại'), findsOneWidget);
    controller.add(null);
    await tester.pump();
    expect(find.text('Không tìm thấy sản phẩm!'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    await controller.close();
  });
  testWidgets('Quote products keep reference price and quote action', (
    tester,
  ) async {
    await showProduct(
      tester,
      Stream.value(
        product({'saleType': 'quote_required', 'referencePrice': 90000}),
      ),
    );
    expect(find.text('90.000đ'), findsOneWidget);
    expect(find.text('(Giá tham khảo)'), findsOneWidget);
    expect(find.text('Gửi Yêu Cầu Báo Giá'), findsOneWidget);
    expect(find.text('Thêm vào giỏ'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'Invalid shared video IDs never fetch Firestore or render a thumbnail',
    (tester) async {
      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: VideoShareCard(
                videoId: 'https://res.cloudinary.com/demo/video/upload/a.mp4',
              ),
            ),
          ),
        ),
      );
      expect(find.text('Dữ liệu chia sẻ video không hợp lệ.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
