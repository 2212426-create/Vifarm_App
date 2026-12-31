import '../../../core/router/detail_navigation.dart';
import '../../../core/services/application_api.dart';
import '../../../core/media/cloudinary_image.dart';
import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../providers/chat_provider.dart';
import '../repositories/chat_repository.dart';
import '../widgets/chat_bubble.dart';
import '../widgets/typing_indicator.dart';
import '../widgets/chat_connection_banner.dart';

/// Màn hình Chat chi tiết giữa 2 người dùng
/// Đã tích hợp: VideoShareCard, Typing Indicator, Read Receipt
class ChatScreen extends ConsumerStatefulWidget {
  final String receiverId;
  final String receiverName;
  final String receiverAvatar;

  const ChatScreen({
    super.key,
    required this.receiverId,
    this.receiverName = '',
    this.receiverAvatar = '',
  });

  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  Timer? _typingTimer;
  String? _roomId;
  late final ChatRepository _chatRepository;
  String? _myUid;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _chatRepository = ref.read(chatRepositoryProvider);
    _myUid = ref.read(authStateProvider).valueOrNull?.uid;
    _messageController.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _stopTyping();
    _messageController.removeListener(_onTextChanged);
    _messageController.dispose();
    _scrollController.dispose();
    _typingTimer?.cancel();
    super.dispose();
  }

  /// Gọi khi text thay đổi → cập nhật typing indicator lên Firebase
  void _onTextChanged() {
    if (_roomId == null || _myUid == null) return;

    if (_messageController.text.trim().isNotEmpty) {
      _chatRepository.setTyping(
        roomId: _roomId!,
        userId: _myUid!,
        isTyping: true,
      );
      // Auto-reset sau 3 giây nếu không gõ thêm
      _typingTimer?.cancel();
      _typingTimer = Timer(const Duration(seconds: 3), _stopTyping);
    } else {
      _stopTyping();
    }
  }

  void _stopTyping() {
    if (_roomId == null || _myUid == null) return;
    try {
      _chatRepository.setTyping(
        roomId: _roomId!,
        userId: _myUid!,
        isTyping: false,
      );
    } catch (_) {}
  }

  Future<bool> _sendMessage({String type = 'text', String? messageText}) async {
    final text = messageText ?? _messageController.text.trim();
    if (_sending || text.isEmpty || _myUid == null) return false;
    final draft = _messageController.text;
    setState(() => _sending = true);

    // Dừng typing khi gửi
    _typingTimer?.cancel();
    _stopTyping();

    try {
      await _chatRepository.sendMessage(
        senderId: _myUid!,
        receiverId: widget.receiverId,
        message: text,
        type: type,
      );

      if (mounted && type == 'text' && _messageController.text == draft) {
        _messageController.clear();
      }
      return true;
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is ApplicationApiException
                  ? error.message.toString()
                  : error is FirebaseException &&
                        error.code == 'permission-denied'
                  ? 'Không có quyền gửi tin nhắn. Nội dung vẫn được giữ.'
                  : 'Chưa gửi được tin nhắn. Kiểm tra kết nối và thử lại.',
            ),
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// Đánh dấu đã xem sau khi load tin nhắn
  void _markAsSeen(String roomId, String currentUid) {
    if (widget.receiverId == 'system_admin') return;
    _chatRepository.markMessagesAsSeen(
      roomId: roomId,
      viewerId: currentUid,
      otherUserId: widget.receiverId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUid = ref.watch(authStateProvider).valueOrNull?.uid;
    final isSystem = widget.receiverId == 'system_admin';

    // Theme-aware colors
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final bubbleInputBg = isDark
        ? const Color(0xFF2C2C2E)
        : const Color(0xFFF0F0F0);
    final inputBarBg = isDark ? const Color(0xFF1E1E1E) : Colors.white;
    final inputBarBorder = isDark
        ? AppTheme.dividerColor
        : const Color(0xFFE3E3E4);

    // Xác định Room ID
    final roomId = currentUid != null
        ? _chatRepository.getRoomId(currentUid, widget.receiverId)
        : '';

    // Bind send/typing to the same account/peer as the history provider.
    // This State can be reused when navigating to a different conversation.
    final nextRoom = roomId.isEmpty ? null : roomId;
    if (_myUid != currentUid || _roomId != nextRoom) {
      final hadConversation = _roomId != null;
      _typingTimer?.cancel();
      _stopTyping();
      _myUid = currentUid;
      _roomId = nextRoom;
      if (hadConversation) _messageController.clear();
    }

    // Theo dõi tin nhắn
    final messagesAsync = ref.watch(chatMessagesProvider(roomId));

    // Trạng thái đang nhập của đối phương
    final isOtherTyping =
        ref
            .watch(typingStatusProvider('$roomId|${widget.receiverId}'))
            .valueOrNull ??
        false;

    // Lấy thông tin thời gian thực của người nhận
    String displayUsername = widget.receiverName.isNotEmpty
        ? widget.receiverName
        : 'Người dùng';
    String displayAvatar = widget.receiverAvatar;
    bool isOnline = false;

    if (!isSystem) {
      final profileAsync = ref.watch(chatProfileProvider(widget.receiverId));
      final onlineAsync = ref.watch(
        userOnlineStatusProvider(widget.receiverId),
      );
      isOnline = onlineAsync.valueOrNull ?? false;

      final p = profileAsync.valueOrNull;
      if (p != null) {
        if (p.username.isNotEmpty) {
          displayUsername = p.username;
        }
        if (p.avatarUrl.isNotEmpty) {
          displayAvatar = p.avatarUrl;
        }
      }
    } else {
      displayUsername = 'Hệ thống TopTop';
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: DetailAppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        titleSpacing: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: cs.onSurface),
          onPressed: () => leaveDetail(context),
        ),
        title: Row(
          children: [
            Stack(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: isSystem
                      ? const Color(0xFFFE2C55).withValues(alpha: 0.1)
                      : cs.surface,
                  backgroundImage: displayAvatar.isNotEmpty
                      ? CachedNetworkImageProvider(
                          cloudinaryImageDelivery(
                            displayAvatar,
                            displayWidth: 40,
                          ),
                          maxWidth: 80,
                        )
                      : null,
                  child: displayAvatar.isEmpty
                      ? Icon(
                          isSystem ? Icons.verified_user_rounded : Icons.person,
                          color: isSystem
                              ? const Color(0xFFFE2C55)
                              : cs.onSurface,
                          size: 20,
                        )
                      : null,
                ),
                if (isOnline)
                  Positioned(
                    right: 0,
                    bottom: 0,
                    child: Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: Colors.green,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: theme.scaffoldBackgroundColor,
                          width: 1.5,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    displayUsername.isNotEmpty ? displayUsername : 'Người dùng',
                    style: TextStyle(
                      color: cs.onSurface,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  if (!isSystem)
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      child: isOtherTyping
                          ? const Text(
                              'Đang nhập...',
                              key: ValueKey('typing'),
                              style: TextStyle(
                                color: AppTheme.primaryColor,
                                fontSize: 11,
                                fontStyle: FontStyle.italic,
                              ),
                            )
                          : Text(
                              isOnline ? 'Đang hoạt động' : 'Ngoại tuyến',
                              key: const ValueKey('status'),
                              style: TextStyle(
                                color: isOnline
                                    ? Colors.green
                                    : AppTheme.textHint,
                                fontSize: 11,
                              ),
                            ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Column(
          children: [
            const ChatConnectionBanner(),
            // Danh sách tin nhắn
            Expanded(
              child: messagesAsync.when(
                data: (messages) {
                  // Đánh dấu seen khi nhận được tin nhắn
                  if (currentUid != null && roomId.isNotEmpty) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (!mounted || _myUid != currentUid || _roomId != roomId)
                        return;
                      _markAsSeen(roomId, currentUid);
                    });
                  }

                  if (messages.isEmpty) {
                    return Center(
                      child: Text(
                        isSystem
                            ? 'Không có thông báo hệ thống nào.'
                            : 'Hãy gửi tin nhắn để bắt đầu cuộc trò chuyện.',
                        style: const TextStyle(
                          color: AppTheme.textHint,
                          fontSize: 13,
                        ),
                      ),
                    );
                  }

                  final reversedMessages = messages.reversed.toList();

                  // Tìm chỉ mục của tin nhắn đã xem mới nhất do mình gửi
                  int latestSeenMsgIndex = -1;
                  for (int i = 0; i < reversedMessages.length; i++) {
                    final msg = reversedMessages[i];
                    if (msg.senderId == currentUid &&
                        msg.isSeenBy(widget.receiverId)) {
                      latestSeenMsgIndex = i;
                      break;
                    }
                  }

                  return ListView.builder(
                    controller: _scrollController,
                    reverse: true,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    itemCount:
                        reversedMessages.length + (isOtherTyping ? 1 : 0),
                    itemBuilder: (context, index) {
                      // Typing indicator ở đầu danh sách (index 0 khi reverse)
                      if (isOtherTyping && index == 0) {
                        return const Padding(
                          padding: EdgeInsets.only(bottom: 4),
                          child: TypingIndicator(),
                        );
                      }

                      final msgIndex = isOtherTyping ? index - 1 : index;
                      final msg = reversedMessages[msgIndex];
                      final isMsgMe = msg.senderId == currentUid;

                      return ChatBubble(
                        message: msg,
                        deliveryPending: isMsgMe && _sending && msgIndex == 0,
                        isMe: isMsgMe,
                        otherUserAvatar: displayAvatar,
                        showSeenAvatar: msgIndex == latestSeenMsgIndex,
                        currentUid: currentUid,
                      );
                    },
                  );
                },
                loading: () => const Center(
                  child: CircularProgressIndicator(
                    valueColor: AlwaysStoppedAnimation<Color>(
                      Color(0xFFFE2C55),
                    ),
                  ),
                ),
                error: (error, _) => _buildErrorWidget(context, error),
              ),
            ),

            // Thanh nhập tin nhắn
            if (isSystem)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: inputBarBg,
                  border: Border(
                    top: BorderSide(color: inputBarBorder, width: 0.5),
                  ),
                ),
                child: Text(
                  'Bạn không thể phản hồi tin nhắn hệ thống này.',
                  style: TextStyle(
                    color: isDark ? AppTheme.textHint : Colors.grey[600],
                    fontSize: 13,
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: inputBarBg,
                  border: Border(
                    top: BorderSide(color: inputBarBorder, width: 0.5),
                  ),
                ),
                child: Row(
                  children: [
                    // Nút gửi ảnh
                    IconButton(
                      icon: const Icon(
                        Icons.camera_alt_outlined,
                        color: AppTheme.textHint,
                      ),
                      tooltip: 'Gửi ảnh tạm dừng: cần lưu trữ riêng tư',
                      onPressed: null,
                    ),
                    // Input field
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          color: bubbleInputBg,
                          borderRadius: BorderRadius.circular(22),
                        ),
                        child: Semantics(
                          identifier: 'chat-message-input',
                          textField: true,
                          child: TextField(
                            controller: _messageController,
                            style: TextStyle(color: cs.onSurface, fontSize: 14),
                            textCapitalization: TextCapitalization.sentences,
                            minLines: 1,
                            maxLines: 4,
                            decoration: InputDecoration(
                              hintText: 'Gửi tin nhắn...',
                              hintStyle: TextStyle(
                                color: isDark
                                    ? AppTheme.textHint
                                    : Colors.grey[500],
                                fontSize: 14,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              errorBorder: InputBorder.none,
                              disabledBorder: InputBorder.none,
                              filled: false,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 10,
                              ),
                            ),
                            onSubmitted: (_) => _sendMessage(),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Nút gửi
                    Semantics(
                      identifier: 'chat-send-message',
                      label: 'G\u1eedi tin nh\u1eafn',
                      button: true,
                      enabled: !_sending,
                      child: Material(
                        color: const Color(0xFFFE2C55),
                        borderRadius: BorderRadius.circular(22),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(22),
                          onTap: _sending ? null : () => _sendMessage(),
                          child: Padding(
                            padding: const EdgeInsets.all(10),
                            child: _sending
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(
                                    Icons.send_rounded,
                                    color: Colors.white,
                                    size: 20,
                                  ),
                          ),
                        ),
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

  Widget _buildErrorWidget(BuildContext context, Object error) {
    final message = error is StateError
        ? error.message.toString()
        : error is FirebaseException && error.code == 'permission-denied'
        ? 'Không có quyền đọc hội thoại hoặc phiên Chat đã hết hiệu lực. Vui lòng thử lại để xác minh quyền truy cập.'
        : 'Chưa tải được lịch sử tin nhắn. Vui lòng kiểm tra kết nối và thử lại.';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.chat_bubble_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _roomId == null
                  ? null
                  : () {
                      ref.invalidate(chatMessagesProvider(_roomId!));
                    },
              icon: const Icon(Icons.refresh),
              label: const Text('Thử lại'),
            ),
          ],
        ),
      ),
    );
  }
}
