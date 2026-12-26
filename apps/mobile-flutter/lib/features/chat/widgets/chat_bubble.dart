import '../../../core/media/cloudinary_image.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/router/shared_content_link.dart';
import '../../../core/constants/app_constants.dart';
import '../models/chat_message_model.dart';
import 'video_share_card.dart';

/// Widget hiển thị bong bóng tin nhắn (trái/phải)
/// Port từ ChatAdapter.java trong Android project
class ChatBubble extends StatelessWidget {
  final ChatMessageModel message;
  final bool isMe;
  final String otherUserAvatar;
  final bool showSeenAvatar;
  final bool deliveryPending;

  /// ID của người dùng hiện tại (để check seen status)
  final String? currentUid;

  const ChatBubble({
    super.key,
    required this.message,
    required this.isMe,
    required this.otherUserAvatar,
    this.showSeenAvatar = false,
    this.deliveryPending = false,
    this.currentUid,
  });

  Widget _buildMessageContent(BuildContext context) {
    final text = message.message;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final shared = sharedContentLink(text);
    if (shared != null && shared.kind != 'video') {
      final label = switch (shared.kind) {
        'product' => 'Xem sản phẩm được chia sẻ',
        'store' => 'Xem gian hàng được chia sẻ',
        'profile' => 'Xem hồ sơ được chia sẻ',
        _ => 'Xem nhật ký được chia sẻ',
      };
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            text,
            style: TextStyle(
              color: isMe
                  ? Colors.white
                  : Theme.of(context).colorScheme.onSurface,
            ),
          ),
          TextButton(
            onPressed: () => context.push(shared.route),
            style: TextButton.styleFrom(
              foregroundColor: isMe ? Colors.white : null,
            ),
            child: Text(label),
          ),
        ],
      );
    }

    // ── 1. Video Share Card ─────────────────────────────────────────────
    if (message.type == 'video_share') {
      final videoId = message.metadata?['videoId'] as String? ?? '';
      if (videoId.isNotEmpty) {
        return VideoShareCard(videoId: videoId);
      }
    }

    // ── 2. Share URL dạng text (link mới và link toptop-share-page cũ) ──
    for (final sharePrefix in AppConstants.shareUrlPrefixes) {
      if (!text.contains(sharePrefix)) continue;
      final startIdx = text.indexOf(sharePrefix);
      final videoId = shared?.kind == 'video' ? shared!.id : '';

      if (videoId.isNotEmpty) {
        return Column(
          crossAxisAlignment: isMe
              ? CrossAxisAlignment.end
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (text.substring(0, startIdx).trim().isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(
                  text.substring(0, startIdx).trim(),
                  style: TextStyle(
                    color: isMe
                        ? Colors.white
                        : (isDark ? Colors.white : Colors.black87),
                    fontSize: 14,
                  ),
                ),
              ),
            VideoShareCard(videoId: videoId),
          ],
        );
      }
    }

    // ── 3. Appeal message ───────────────────────────────────────────────
    final legacyAppeal = RegExp(
      r'\[APPEAL:[A-Za-z0-9_-]{1,128}\]$',
    ).firstMatch(text);
    if (legacyAppeal != null) {
      final displayText = text.substring(0, legacyAppeal.start).trimRight();
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (displayText.isNotEmpty)
            Text(
              displayText,
              style: TextStyle(
                color: isMe
                    ? Colors.white
                    : Theme.of(context).colorScheme.onSurface,
              ),
            ),
          TextButton(
            onPressed: () => context.push('/my-copyright-videos'),
            child: const Text('Quản lý video và khiếu nại'),
          ),
        ],
      );
    }

    if (message.type == 'sticker') {
      return CachedNetworkImage(
        imageUrl: cloudinaryImageDelivery(text, displayWidth: 240),
        height: 100,
        width: 100,
        fit: BoxFit.contain,
      );
    }

    // ── 5. Image message ────────────────────────────────────────────────
    if (message.type == 'image') {
      return GestureDetector(
        onTap: () {
          // Full screen preview logic could go here
        },
        child: Container(
          constraints: const BoxConstraints(
            minWidth: 100,
            minHeight: 100,
            maxWidth: 240,
            maxHeight: 320,
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: CachedNetworkImage(
              imageUrl: cloudinaryImageDelivery(text, displayWidth: 240),
              placeholder: (context, url) => Container(
                width: 150,
                height: 150,
                color: isDark ? Colors.grey[900] : Colors.grey[200],
                child: const Center(child: CircularProgressIndicator()),
              ),
              errorWidget: (context, url, error) => const Icon(Icons.error),
              fit: BoxFit.cover,
            ),
          ),
        ),
      );
    }

    // ── 6. Tin nhắn văn bản thông thường ───────────────────────────────
    return Text(
      text,
      style: TextStyle(
        color: isMe ? Colors.white : (isDark ? Colors.white : Colors.black87),
        fontSize: 14,
      ),
    );
  }

  /// Timestamp ngắn gọn (giờ:phút)
  String _formatTime(int timestamp) {
    final dt = DateTime.fromMillisecondsSinceEpoch(timestamp);
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Widget Read Receipt (tick xanh / xám hoặc avatar đối phương khi đã đọc)
  Widget _buildReadReceipt(BuildContext context) {
    if (!isMe) return const SizedBox.shrink();
    if (deliveryPending) {
      return const Padding(
        padding: EdgeInsets.only(top: 4),
        child: Text('Đang gửi…', style: TextStyle(fontSize: 11)),
      );
    }

    final receiverId = message.receiverId;
    final isSeen = message.isSeenBy(receiverId);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return Padding(
      padding: const EdgeInsets.only(top: 3, right: 2),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Timestamp nhỏ
          Text(
            _formatTime(message.timestamp),
            style: TextStyle(
              color: isDark ? Colors.white30 : Colors.black38,
              fontSize: 10,
            ),
          ),
          const SizedBox(width: 6),
          // Nếu là tin nhắn đã xem mới nhất -> Hiển thị avatar tròn nhỏ của đối phương
          if (showSeenAvatar && otherUserAvatar.isNotEmpty)
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: isDark ? Colors.black : Colors.white,
                  width: 1.0,
                ),
              ),
              child: ClipOval(
                child: CachedNetworkImage(
                  imageUrl: cloudinaryImageDelivery(
                    otherUserAvatar,
                    displayWidth: 40,
                  ),
                  fit: BoxFit.cover,
                  errorWidget: (context, url, error) => Container(
                    color: Colors.grey,
                    child: const Icon(
                      Icons.person,
                      size: 8,
                      color: Colors.white,
                    ),
                  ),
                ),
              ),
            )
          else if (showSeenAvatar) // Nếu avatar trống nhưng cần hiển thị avatar seen
            Container(
              width: 14,
              height: 14,
              decoration: BoxDecoration(
                color: const Color(0xFFFE2C55).withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.person,
                size: 8,
                color: Color(0xFFFE2C55),
              ),
            )
          else if (!isSeen) // Nếu chưa xem -> hiển thị double tick xám nhạt (sent)
            SizedBox(
              width: 18,
              height: 14,
              child: Stack(
                children: [
                  Icon(
                    Icons.done,
                    size: 14,
                    color: isDark ? Colors.white54 : Colors.black26,
                  ),
                  Positioned(
                    left: 4,
                    child: Icon(
                      Icons.done,
                      size: 14,
                      color: isDark ? Colors.white54 : Colors.black26,
                    ),
                  ),
                ],
              ),
            )
          else // Tin nhắn đã xem cũ -> chỉ cần double tick xanh nhỏ hoặc không hiển thị gì (ẩn đi để tăng tính tối giản)
            SizedBox(
              width: 18,
              height: 14,
              child: Stack(
                children: [
                  Icon(
                    Icons.done,
                    size: 14,
                    color: isDark
                        ? const Color(0xFF25F4EE)
                        : const Color(0xFF0095F6),
                  ),
                  Positioned(
                    left: 4,
                    child: Icon(
                      Icons.done,
                      size: 14,
                      color: isDark
                          ? const Color(0xFF25F4EE)
                          : const Color(0xFF0095F6),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  bool get _isVideoShare =>
      message.type == 'video_share' ||
      AppConstants.shareUrlPrefixes.any(message.message.contains);

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        mainAxisAlignment: isMe
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          // Avatar người gửi đến (chỉ hiển thị ở bên trái)
          if (!isMe) ...[
            CircleAvatar(
              radius: 15,
              backgroundColor: isDark ? Colors.grey[800] : Colors.grey[300],
              backgroundImage: otherUserAvatar.isNotEmpty
                  ? CachedNetworkImageProvider(
                      cloudinaryImageDelivery(
                        otherUserAvatar,
                        displayWidth: 40,
                      ),
                      maxWidth: 80,
                    )
                  : null,
              child: otherUserAvatar.isEmpty
                  ? Icon(
                      Icons.person,
                      color: isDark ? Colors.white : Colors.black54,
                      size: 16,
                    )
                  : null,
            ),
            const SizedBox(width: 8),
          ],

          // Bong bóng tin nhắn
          Flexible(
            child: Column(
              crossAxisAlignment: isMe
                  ? CrossAxisAlignment.end
                  : CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // Nội dung bubble
                _isVideoShare
                    // Video share card không có padding bubble
                    ? _buildMessageContent(context)
                    : Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: isMe
                              ? const Color(0xFFFE2C55)
                              : (isDark
                                    ? const Color(0xFF242428)
                                    : const Color(0xFFEEEEEE)),
                          borderRadius: BorderRadius.only(
                            topLeft: const Radius.circular(16),
                            topRight: const Radius.circular(16),
                            bottomLeft: Radius.circular(isMe ? 16 : 4),
                            bottomRight: Radius.circular(isMe ? 4 : 16),
                          ),
                        ),
                        child: _buildMessageContent(context),
                      ),

                // Timestamp + Read Receipt (chỉ hiển thị cho tin nhắn của mình)
                if (isMe) _buildReadReceipt(context),

                // Timestamp đơn giản cho tin nhắn người khác
                if (!isMe && message.timestamp > 0)
                  Padding(
                    padding: const EdgeInsets.only(top: 3, left: 2),
                    child: Text(
                      _formatTime(message.timestamp),
                      style: TextStyle(
                        color: isDark ? Colors.white38 : Colors.black38,
                        fontSize: 10,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          if (isMe) const SizedBox(width: 4),
        ],
      ),
    );
  }
}
