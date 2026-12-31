import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/theme/app_theme.dart';
import '../models/notification_model.dart';
import '../models/notification_time.dart';

/// Widget hiển thị một dòng thông báo (Like, Comment, Follow, Chat, Warning)
/// Port từ NotificationAdapter.java và InboxActivity.java
class NotificationTile extends StatefulWidget {
  final NotificationModel notification;
  final Future<void> Function()? onRead;
  final bool Function()? canOpen;

  const NotificationTile({
    super.key,
    required this.notification,
    this.onRead,
    this.canOpen,
  });

  @override
  State<NotificationTile> createState() => _NotificationTileState();
}

class _NotificationTileState extends State<NotificationTile> {
  NotificationModel get notification => widget.notification;
  bool _opening = false;

  /// Tính toán thời gian tương đối giống Java
  String _formatTime(int timestamp) {
    return notificationRelativeTime(timestamp);
  }

  /// Trả về chuỗi mô tả hành động bằng tiếng Việt
  String _getActionText(String action) {
    if (action.startsWith('APPEAL_REQUEST')) {
      final parts = action.split('|');
      final reason = parts.length > 2
          ? parts[2]
          : 'Vi phạm tiêu chuẩn cộng đồng';
      return 'Video bị tố cáo vì: $reason. Bấm vào đây để kháng cáo.';
    }

    switch (action) {
      case 'video_approved':
        return 'đã phê duyệt video của bạn${notification.assetVersion == null ? '' : ' (phiên bản ${notification.assetVersion})'}.';
      case 'video_rejected':
        return 'đã từ chối video của bạn${notification.assetVersion == null ? '' : ' (phiên bản ${notification.assetVersion})'}.';
      case 'video_appeal_approved':
        return 'đã chấp nhận khiếu nại video của bạn${notification.assetVersion == null ? '' : ' (phiên bản ${notification.assetVersion})'}.';
      case 'video_appeal_rejected':
        return 'đã từ chối khiếu nại video của bạn${notification.assetVersion == null ? '' : ' (phiên bản ${notification.assetVersion})'}.';
      case AppConstants.actionOrder:
        return 'đã cập nhật đơn hàng của bạn.';
      case 'store_approved':
        return 'hồ sơ gian hàng của bạn đã được phê duyệt.';
      case 'store_needs_changes':
        return 'hồ sơ gian hàng của bạn cần bổ sung.';
      case 'store_rejected':
        return 'hồ sơ gian hàng của bạn đã bị từ chối.';
      case 'store_review':
        return 'đã cập nhật hồ sơ gian hàng của bạn.';
      case 'quote_requested':
        return 'đã gửi yêu cầu báo giá.';
      case 'quote_quoted':
        return 'đã phản hồi yêu cầu báo giá.';
      case 'quote_accepted':
        return 'đã chấp nhận báo giá.';
      case 'quote_rejected':
        return 'đã từ chối yêu cầu báo giá của bạn.';
      case AppConstants.actionFollow:
        return 'đã bắt đầu theo dõi bạn.';
      case AppConstants.actionComment:
        return 'đã bình luận về video của bạn.';
      case AppConstants.actionLike:
        return 'đã thích video của bạn.';
      case AppConstants.actionChat:
        return 'đã gửi tin nhắn cho bạn.';
      default:
        return 'đã gửi một thông báo.';
    }
  }

  /// Lấy Icon & màu tương ứng cho loại thông báo
  Widget _getNotificationIcon(String action) {
    IconData iconData;
    Color iconColor;
    Color bgColor;

    if (action.startsWith('APPEAL_REQUEST')) {
      iconData = Icons.warning_amber_rounded;
      iconColor = Colors.orange;
      bgColor = Colors.orange.withValues(alpha: 0.1);
    } else {
      switch (action) {
        case AppConstants.actionFollow:
          iconData = Icons.person_add_rounded;
          iconColor = Colors.blue;
          bgColor = Colors.blue.withValues(alpha: 0.1);
          break;
        case AppConstants.actionComment:
          iconData = Icons.chat_bubble_rounded;
          iconColor = Colors.green;
          bgColor = Colors.green.withValues(alpha: 0.1);
          break;
        case AppConstants.actionLike:
          iconData = Icons.favorite_rounded;
          iconColor = const Color(0xFFFE2C55); // TikTok Red/Pink
          bgColor = const Color(0xFFFE2C55).withValues(alpha: 0.1);
          break;
        case AppConstants.actionChat:
          iconData = Icons.mail_rounded;
          iconColor = Colors.purple;
          bgColor = Colors.purple.withValues(alpha: 0.1);
          break;
        case AppConstants.actionOrder:
          iconData = Icons.local_shipping_rounded;
          iconColor = Colors.teal;
          bgColor = Colors.teal.withValues(alpha: 0.1);
          break;
        case 'store_approved':
        case 'store_needs_changes':
        case 'store_rejected':
          iconData = Icons.storefront_rounded;
          iconColor = Colors.indigo;
          bgColor = Colors.indigo.withValues(alpha: 0.1);
          break;
        case 'quote_rejected':
          iconData = Icons.request_quote_rounded;
          iconColor = Colors.deepOrange;
          bgColor = Colors.deepOrange.withValues(alpha: 0.1);
          break;
        default:
          iconData = Icons.notifications_rounded;
          iconColor = Colors.grey;
          bgColor = Colors.grey.withValues(alpha: 0.1);
      }
    }

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(color: bgColor, shape: BoxShape.circle),
      child: Icon(iconData, color: iconColor, size: 22),
    );
  }

  // Legacy report IDs are staff-only. Open the current owner-scoped flow;
  // its submission validates the video version, decision and evidence.
  @override
  Widget build(BuildContext context) {
    final isAppeal = notification.action.startsWith('APPEAL_REQUEST');
    final colors = Theme.of(context).colorScheme;

    return InkWell(
      onTap: () async {
        if (_opening || widget.canOpen?.call() == false) return;
        _opening = true;
        final notification = widget.notification;
        final onRead = widget.onRead;
        final target = notification.targetLocation;
        try {
          if (target == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text(
                  'Thông báo này chưa có liên kết hợp lệ. Trạng thái đọc được giữ nguyên.',
                ),
              ),
            );
            return;
          }
          if (!notification.isRead && onRead != null) {
            try {
              await onRead();
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Chưa thể đánh dấu đã đọc. Vui lòng thử lại.',
                    ),
                  ),
                );
              }
              return;
            }
            if (!context.mounted) return;
          }
          if (!context.mounted ||
              widget.notification.notificationId !=
                  notification.notificationId ||
              widget.canOpen?.call() == false) {
            return;
          }
          // Keep this tile single-flight until the destination closes. An
          // already-read notice has no acknowledgement await to debounce taps.
          await context.push(target);
        } finally {
          _opening = false;
        }
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: notification.isRead
              ? null
              : colors.primaryContainer.withValues(alpha: 0.18),
          border: const Border(
            bottom: BorderSide(color: AppTheme.dividerColor, width: 0.5),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _getNotificationIcon(notification.action),
            const SizedBox(width: 12),
            if (!notification.isRead) ...[
              Icon(
                Icons.circle,
                size: 8,
                color: colors.primary,
                semanticLabel: 'Chưa đọc',
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '@${notification.fromUsername}',
                    style: TextStyle(
                      color: colors.onSurface,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  RichText(
                    text: TextSpan(
                      style: TextStyle(
                        color: colors.onSurfaceVariant,
                        fontSize: 14,
                      ),
                      children: [
                        TextSpan(
                          text: _getActionText(notification.action),
                          style: TextStyle(
                            color: isAppeal
                                ? Colors.orange
                                : colors.onSurfaceVariant,
                          ),
                        ),
                        const TextSpan(text: '  '),
                        TextSpan(
                          text: _formatTime(notification.timestamp),
                          style: const TextStyle(
                            color: AppTheme.textHint,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
