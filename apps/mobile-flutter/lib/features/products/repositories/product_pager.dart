import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/firebase_providers.dart';
import '../../../core/utils/text_utils.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/product_model.dart';
import 'product_repository.dart';

typedef ProductFilter = ({
  String? seller,
  bool owner,
  String? status,
  String? category,
  String? region,
  String? saleType,
  String? query,
});

final productPagerProvider = StateNotifierProvider.autoDispose
    .family<ProductPager, ProductPageState, ProductFilter>((ref, filter) {
      final uid = ref.watch(currentUserProvider)?.uid;
      Query<Map<String, dynamic>> query = ref
          .watch(firestoreProvider)
          .collection('products');
      if (filter.owner && (uid == null || uid != filter.seller)) {
        return ProductPager(
          query: query,
          matches: (_) => false,
          accessError: StateError(
            'Phiên thay đổi. Hãy tải lại sản phẩm gian hàng.',
          ),
        );
      }
      if (filter.seller != null) {
        query = query.where('sellerId', isEqualTo: filter.seller);
      }
      if (!filter.owner) {
        query = query
            .where('status', isEqualTo: 'active')
            .where('moderationStatus', isEqualTo: 'approved');
      } else if (_specified(filter.status)) {
        query = query.where('status', isEqualTo: filter.status);
      }
      if (_specified(filter.category)) {
        query = query.where('category', isEqualTo: filter.category);
      }
      if (_specified(filter.saleType)) {
        query = query.where('saleType', isEqualTo: filter.saleType);
      }
      final term = TextUtils.removeDiacritics(
        (filter.query ?? '').trim().toLowerCase(),
      );
      return ProductPager(
        query: query,
        matches: (p) =>
            (!_specified(filter.region) ||
                ProductRepository.isRegionMatched(p.region, filter.region!)) &&
            (term.isEmpty ||
                TextUtils.removeDiacritics(
                  '${p.name} ${p.description}'.toLowerCase(),
                ).contains(term)),
      );
    });

bool _specified(String? value) =>
    value != null && value.isNotEmpty && value != 'Tất cả';

class ProductPageState {
  final List<ProductModel> items;
  final bool loading, hasMore;
  final Object? error;
  const ProductPageState({
    this.items = const [],
    this.loading = false,
    this.hasMore = true,
    this.error,
  });
  AsyncValue<List<ProductModel>> get content => items.isNotEmpty
      ? AsyncData(items)
      : loading
      ? const AsyncLoading()
      : error != null
      ? AsyncError(error!, StackTrace.current)
      : AsyncData(items);
}

/// Document-ID order includes legacy documents without createdAt and needs no
/// new composite sort index. Cursor values survive deletion of the boundary.
/// Live, disjoint ID ranges keep loaded rows current without a shifting limit.
class ProductPager extends StateNotifier<ProductPageState> {
  final Query<Map<String, dynamic>> query;
  final bool Function(ProductModel) matches;
  final int pageSize;
  final Object? accessError;
  final _subscriptions =
      <StreamSubscription<QuerySnapshot<Map<String, dynamic>>>>[];
  final _pages = <List<ProductModel>>[];
  String? _cursor;
  int _generation = 0;
  ProductPager({
    required this.query,
    required this.matches,
    this.pageSize = 30,
    this.accessError,
  }) : super(
         accessError == null
             ? const ProductPageState()
             : ProductPageState(error: accessError, hasMore: false),
       ) {
    if (accessError == null) unawaited(loadNext());
  }

  Future<void> loadNext() async {
    if (!mounted || accessError != null || state.loading || !state.hasMore)
      return;
    final generation = _generation;
    state = ProductPageState(
      items: state.items,
      loading: true,
      hasMore: state.hasMore,
    );
    try {
      var next = query.orderBy(FieldPath.documentId);
      final previous = _cursor;
      if (previous != null) next = next.startAfter([previous]);
      final result = await next
          .limit(pageSize)
          .get(const GetOptions(source: Source.server));
      if (!mounted || generation != _generation) return;
      final more = result.docs.length == pageSize;
      if (result.docs.isEmpty) {
        state = ProductPageState(items: state.items, hasMore: false);
        return;
      }
      final end = result.docs.last.id;
      final index = _pages.length;
      _pages.add(_decode(result));
      _cursor = end;
      _publish(hasMore: more);
      _subscriptions.add(
        next
            .endAt([end])
            .snapshots()
            .listen(
              (snapshot) {
                if (!mounted || generation != _generation) return;
                try {
                  _pages[index] = _decode(snapshot);
                  _publish(loading: state.loading, hasMore: state.hasMore);
                } catch (error) {
                  _publish(error: error, hasMore: state.hasMore);
                }
              },
              onError: (Object error, StackTrace stack) {
                if (mounted && generation == _generation) {
                  _publish(
                    error: error,
                    loading: state.loading,
                    hasMore: state.hasMore,
                  );
                }
              },
            ),
      );
    } catch (error) {
      if (mounted && generation == _generation) {
        _publish(error: error, hasMore: true);
      }
    }
  }

  List<ProductModel> _decode(QuerySnapshot<Map<String, dynamic>> snapshot) =>
      snapshot.docs
          .map((d) => ProductModel.fromMap(d.data(), d.id))
          .where(matches)
          .toList();

  void _publish({bool loading = false, bool hasMore = true, Object? error}) {
    final rows = {
      for (final page in _pages)
        for (final item in page) item.id: item,
    };
    final items = rows.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    state = ProductPageState(
      items: List.unmodifiable(items),
      loading: loading,
      hasMore: hasMore,
      error: error,
    );
  }

  Future<void> refresh() async {
    if (accessError != null) return;
    ++_generation;
    final old = List.of(_subscriptions);
    _subscriptions.clear();
    _pages.clear();
    _cursor = null;
    state = const ProductPageState();
    await Future.wait(old.map((s) => s.cancel()));
    if (mounted) await loadNext();
  }

  @override
  void dispose() {
    ++_generation;
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    super.dispose();
  }
}

class ProductPageControls extends StatelessWidget {
  final ProductPageState page;
  final ProductPager pager;
  const ProductPageControls({
    super.key,
    required this.page,
    required this.pager,
  });
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      if (page.hasMore && !page.loading)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(
            'Kết quả chỉ gồm các trang đã tải. Tải thêm để tìm tiếp.',
          ),
        ),
      if (page.loading)
        const Padding(
          padding: EdgeInsets.all(8),
          child: CircularProgressIndicator(),
        )
      else if (page.error != null)
        TextButton(
          onPressed: pager.refresh,
          child: const Text('Không tải được. Thử lại'),
        )
      else if (page.hasMore)
        TextButton(
          onPressed: pager.loadNext,
          child: const Text('Tải thêm sản phẩm'),
        )
      else
        const Padding(
          padding: EdgeInsets.all(8),
          child: Text('Đã tải hết sản phẩm.'),
        ),
      if (!page.loading)
        TextButton(onPressed: pager.refresh, child: const Text('Làm mới')),
    ],
  );
}
