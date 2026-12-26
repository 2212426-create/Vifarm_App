import '../../../core/router/detail_navigation.dart';
import 'package:toptop_flutter/core/router/auth_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../repositories/quote_repository.dart';
import '../widgets/quote_card_widget.dart';

/// Màn hình Quản lý Yêu Cầu Báo Giá (Cho cả Người mua & Người bán)
class QuoteRequestsScreen extends ConsumerWidget {
  final String? quoteId;
  const QuoteRequestsScreen({super.key, this.quoteId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final currentUser = ref.watch(currentUserProvider);

    if (currentUser == null) {
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Yêu cầu báo giá')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.sell_outlined,
                size: 64,
                color: AppColors.primary,
              ),
              const SizedBox(height: 16),
              const Text('Vui lòng đăng nhập để xem các báo giá!'),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: () => requestAuthentication(context),
                child: const Text('Đăng nhập'),
              ),
            ],
          ),
        ),
      );
    }

    final quotesAsync = ref.watch(userQuotesStreamProvider(currentUser.uid));
    final targetId = quoteId?.trim();
    final focused = targetId != null && targetId.isNotEmpty;

    return Scaffold(
      appBar: DetailAppBar(
        title: Text(focused ? 'Chi tiết báo giá' : 'Yêu Cầu Báo Giá'),
      ),
      body: quotesAsync.when(
        data: (quotes) {
          final visible = focused
              ? quotes.where((quote) => quote.id == targetId).toList()
              : quotes;
          if (visible.isEmpty) {
            return Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.sell_outlined, size: 64, color: Colors.grey),
                  const SizedBox(height: 16),
                  Text(
                    focused
                        ? 'Không tìm thấy báo giá hoặc bạn không còn quyền truy cập.'
                        : 'Chưa có yêu cầu báo giá nào.',
                  ),
                  if (focused)
                    TextButton(
                      onPressed: () => context.go('/quote-requests'),
                      child: const Text('Xem tất cả báo giá'),
                    ),
                ],
              ),
            );
          }

          return ListView.builder(
            padding: const EdgeInsets.all(12),
            itemCount: visible.length + (focused ? 1 : 0),
            itemBuilder: (context, index) {
              if (focused && index == 0) {
                return TextButton(
                  onPressed: () => context.go('/quote-requests'),
                  child: const Text('Xem tất cả báo giá'),
                );
              }
              final quote = visible[index - (focused ? 1 : 0)];
              return QuoteCardWidget(key: ValueKey(quote.id), quote: quote);
            },
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Chưa tải được báo giá. Kiểm tra kết nối và thử lại.'),
              TextButton(
                onPressed: () =>
                    ref.invalidate(userQuotesStreamProvider(currentUser.uid)),
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
