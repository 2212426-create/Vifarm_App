import '../../../core/router/detail_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/chat_provider.dart';
import '../widgets/notification_tile.dart';
import '../../auth/providers/auth_provider.dart';

/// Màn hình thông báo hoạt động (Follow, Like, Comment, Chat, Appeals)
/// Port từ InboxActivity.java trong Android project
class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notificationsAsync = ref.watch(notificationsProvider);
    final ownerUid = ref.watch(currentUserProvider)?.uid;
    final colors = Theme.of(context).colorScheme;
    final background = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: background,
      appBar: DetailAppBar(
        backgroundColor: background,
        elevation: 0,
        leading: BackButton(
          color: colors.onSurface,
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/inbox'),
        ),
        title: Text(
          'Tất cả hoạt động',
          style: TextStyle(
            color: colors.onSurface,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: notificationsAsync.when(
        skipLoadingOnRefresh: false,
        skipError: false,
        data: (notifications) {
          if (notifications.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.notifications_none_rounded,
                    size: 64,
                    color: colors.onSurfaceVariant,
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Chưa có hoạt động nào',
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Thông báo hoạt động của bạn sẽ xuất hiện ở đây',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            );
          }

          return ListView.builder(
            itemCount: notifications.length,
            itemBuilder: (context, index) {
              final notif = notifications[index];
              return NotificationTile(
                key: ValueKey('$ownerUid:${notif.notificationId}'),
                notification: notif,
                canOpen: () =>
                    ownerUid != null &&
                    ref.read(currentUserProvider)?.uid == ownerUid,
                onRead: () async {
                  final uid = ownerUid;
                  if (uid == null ||
                      ref.read(currentUserProvider)?.uid != uid) {
                    throw StateError('Phiên đăng nhập đã thay đổi.');
                  }
                  await ref
                      .read(chatRepositoryProvider)
                      .markNotificationRead(uid, notif.notificationId);
                  if (ref.read(currentUserProvider)?.uid != uid) {
                    throw StateError('Phiên đăng nhập đã thay đổi.');
                  }
                },
              );
            },
          );
        },
        loading: () => const Center(
          child: CircularProgressIndicator(
            valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFFE2C55)),
          ),
        ),
        error: (error, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Không thể tải thông báo. Vui lòng kiểm tra kết nối và thử lại.',
                style: TextStyle(color: colors.error),
              ),
              TextButton(
                onPressed: () => ref.invalidate(notificationsProvider),
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
