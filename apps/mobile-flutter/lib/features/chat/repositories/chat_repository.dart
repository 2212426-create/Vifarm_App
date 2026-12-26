import '../../../core/services/chat_session.dart';
import '../../../core/services/application_api.dart';
import 'dart:convert';
import 'group_chat_repository.dart';
import 'pending_delivery_ids.dart';
// ignore_for_file: prefer_initializing_formals

import 'package:cloud_firestore/cloud_firestore.dart' hide Transaction;
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../models/chat_message_model.dart';
import '../models/chat_read_state.dart';
import '../models/notification_model.dart';
import '../../video_feed/models/video_access.dart';

bool chatSessionMatchesUser(String requestedUid, String? authenticatedUid) =>
    requestedUid.trim().isNotEmpty && authenticatedUid == requestedUid;

String _deliveryKey(Object? value) {
  Object? canonical(Object? item) {
    if (item is Map) {
      final keys = item.keys.cast<String>().toList()..sort();
      return {for (final key in keys) key: canonical(item[key])};
    }
    if (item is List) return item.map(canonical).toList();
    return item;
  }

  return jsonEncode(canonical(value));
}

class _PendingChatDelivery {
  _PendingChatDelivery(this.id, this.payload);
  String id;
  final Map<String, dynamic> payload;
  int attempts = 0;
  Future<void>? inFlight;
}

/// Repository quản lý Chat, Presence & Notifications trên Realtime Database & Firestore
/// Port từ ChatActivity.java, InboxFragment.java, InboxActivity.java và GlobalVariable.java
class ChatRepository {
  final ChatSession _session;
  final ApplicationApi _api;
  final String? Function() _currentUid;
  final String Function() _messageId;
  final PendingDeliveryIds? _deliveryIds;
  final Map<String, _PendingChatDelivery> _pendingDeliveries = {};
  final _readReceipts = <(String, String, String), Future<void>>{};
  final _readAgain = <(String, String, String)>{};
  final FirebaseFirestore _firestore;
  final FirebaseDatabase _database;

  ChatRepository({
    required FirebaseFirestore firestore,
    required FirebaseDatabase database,
    ChatSession? session,
    ApplicationApi? api,
    String? Function()? currentUid,
    String Function()? messageId,
    PendingDeliveryIds? deliveryIds,
  }) : _firestore = firestore,
       _database = database,
       _session = session ?? ChatSession(),
       _api = api ?? ApplicationApi(),
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid),
       _messageId = messageId ?? (() => firestore.collection('chats').doc().id),
       _deliveryIds = deliveryIds;

  /// Tạo Room ID duy nhất từ hai user ID (sắp xếp tăng dần theo bảng chữ cái)
  String getRoomId(String id1, String id2) {
    return (id1.compareTo(id2) < 0) ? '${id1}_$id2' : '${id2}_$id1';
  }

  void _requireSender(String senderId) {
    if (_currentUid() != senderId) {
      throw StateError('Phiên đăng nhập đã thay đổi.');
    }
  }

  Future<void> _deliver(
    String key,
    String senderId,
    Map<String, dynamic> payload,
    Future<void> Function(_PendingChatDelivery attempt) send,
  ) {
    _requireSender(senderId);
    final text = payload['message'];
    if (text is! String || text.trim().isEmpty || text.length > 4000) {
      throw ArgumentError('Tin nhắn phải có từ 1 đến 4000 ký tự.');
    }
    if (!_pendingDeliveries.containsKey(key) &&
        _pendingDeliveries.length >= 100) {
      throw StateError(
        'Hãy xác nhận các tin nhắn đang chờ trước khi gửi thêm.',
      );
    }
    final attempt = _pendingDeliveries.putIfAbsent(
      key,
      () => _PendingChatDelivery(_messageId(), payload),
    );
    if (attempt.inFlight != null) return attempt.inFlight!;
    final pending = (() async {
      try {
        final ids = _deliveryIds;
        if (ids != null) {
          final receipt = await ids.reserve(senderId, key, attempt.id);
          _requireSender(senderId);
          attempt.id = receipt.id;
          if (receipt.resumed && attempt.attempts == 0) attempt.attempts = 1;
        }
        await send(attempt);
        _requireSender(senderId);
        await _deliveryIds?.complete(senderId, key, attempt.id);
        _requireSender(senderId);
        _pendingDeliveries.remove(key);
      } finally {
        attempt.inFlight = null;
      }
    })();
    attempt.inFlight = pending;
    return pending;
  }

  /// Gửi tin nhắn với type và metadata tùy chọn
  Future<void> sendMessage({
    required String senderId,
    required String receiverId,
    required String message,
    String type = 'text',
    Map<String, dynamic>? metadata,
  }) async {
    final payload = <String, dynamic>{
      'message': message,
      'type': type,
      'metadata': metadata,
    };
    final key = _deliveryKey([senderId, receiverId, payload]);
    await _deliver(
      key,
      senderId,
      payload,
      (attempt) => _sendDirect(
        senderId: senderId,
        receiverId: receiverId,
        message: attempt.payload['message'] as String,
        type: attempt.payload['type'] as String,
        metadata: attempt.payload['metadata'] as Map<String, dynamic>?,
        messageId: attempt.id,
        retry: attempt.attempts++ > 0,
      ),
    );
  }

  Future<void> _sendDirect({
    required String senderId,
    required String receiverId,
    required String message,
    required String type,
    Map<String, dynamic>? metadata,
    required String messageId,
    required bool retry,
  }) async {
    Future<bool> committed() async {
      _requireSender(senderId);
      final receipt = await _api.post('/v1/chat/message-receipt', {
        'peerId': receiverId,
        'messageId': messageId,
        'payload': {'message': message, 'type': type, 'metadata': metadata},
      });
      _requireSender(senderId);
      if (receipt['committed'] == true && receipt['matches'] != true) {
        throw StateError('Mã tin nhắn đã có nội dung khác.');
      }
      return receipt['committed'] == true;
    }

    try {
      if (senderId.trim().isEmpty ||
          receiverId.trim().isEmpty ||
          senderId == receiverId ||
          message.trim().isEmpty ||
          message.length > 4000) {
        throw ArgumentError('Tin nhắn hoặc người nhận không hợp lệ.');
      }
      final timestamp = ServerValue.timestamp;
      final roomId = getRoomId(senderId, receiverId);
      await _session.renew(receiverId);
      _requireSender(senderId);
      if (retry && await committed()) return;

      final msgKey = messageId;

      final Map<String, dynamic> msgData = {
        'senderId': senderId,
        'receiverId': receiverId,
        'message': message,
        'timestamp': timestamp,
        'type': type,
        'metadata': metadata,
      };

      // Chuẩn bị cập nhật đa điểm (multi-path updates)
      final Map<String, dynamic> updates = {};

      // Ghi tin nhắn
      updates['/Chats/$roomId/$msgKey'] = msgData;
      updates['/chat_delivery_events/$msgKey'] = {
        'roomId': roomId,
        'messageId': msgKey,
        'actorUid': senderId,
        'status': 'pending',
        'createdAt': timestamp,
      };

      // Cập nhật ChatList cho người gửi
      final senderPreview = {
        'isRead': true,
        'id': receiverId,
        'lastMessage': message,
        'lastMessageType': type,
        'timestamp': timestamp,
        'roomId': roomId,
        'messageId': msgKey,
      };

      // Cập nhật ChatList cho người nhận
      final receiverPreview = {
        'isRead': false,
        'id': senderId,
        'lastMessage': message,
        'lastMessageType': type,
        'timestamp': timestamp,
        'roomId': roomId,
        'messageId': msgKey,
      };
      // Update fields so receiving a message does not reset a user's pin.
      for (final field in senderPreview.entries) {
        updates['/ChatList/$senderId/$receiverId/${field.key}'] = field.value;
      }
      for (final field in receiverPreview.entries) {
        updates['/ChatList/$receiverId/$senderId/${field.key}'] = field.value;
      }

      // Thực hiện cập nhật đồng thời
      try {
        await _database.ref().update(updates);
      } catch (_) {
        // A racing original write may have committed after the first receipt.
        // Only a trusted server read can confirm it; local RTDB cache cannot.
        if (retry && await committed()) return;
        rethrow;
      }

      // Cross-user notifications must be created by a trusted backend.
    } catch (e) {
      debugPrint("Firebase Database send message error: $e");
      rethrow;
    }
  }

  /// Gửi tin nhắn chia sẻ video (type: video_share) với metadata đầy đủ
  Future<void> sendGroupMessage({
    required String groupId,
    required String senderId,
    required String text,
    String type = 'text',
    Map<String, dynamic>? metadata,
  }) async {
    final payload = <String, dynamic>{
      'message': text,
      'type': type,
      'metadata': metadata,
    };
    final key = _deliveryKey([senderId, groupId, 'group', payload]);
    await _deliver(
      key,
      senderId,
      payload,
      (attempt) =>
          GroupChatRepository(_firestore, currentUid: _currentUid).send(
            groupId: groupId,
            senderId: senderId,
            text: attempt.payload['message'] as String,
            type: attempt.payload['type'] as String,
            metadata: attempt.payload['metadata'] as Map<String, dynamic>?,
            messageId: attempt.id,
          ),
    );
  }

  Future<void> sendVideoShare({
    required String senderId,
    required String receiverId,
    required String videoId,
    String? caption,
    bool isGroup = false,
    Map<String, dynamic>? videoMeta,
  }) async {
    _requireSender(senderId);
    if (videoId.trim().isEmpty || videoId.contains('/')) {
      throw ArgumentError('Mã video chia sẻ không hợp lệ.');
    }
    final video = await _firestore
        .collection('videos')
        .doc(videoId)
        .get(const GetOptions(source: Source.server));
    final data = video.data();
    _requireSender(senderId);
    if (data == null) throw StateError('Video không còn tồn tại.');
    // Only public, approved videos may be redistributed to other accounts.
    final access = videoAccess(data, null);
    if (access != VideoAccess.allowed) {
      throw StateError(videoAccessMessage(access));
    }
    final canonicalMetadata = <String, dynamic>{
      'videoId': video.id,
      'description': data['description'] ?? '',
      'authorId': data['authorId'] ?? '',
      'thumbnailUri': data['thumbnailUri'] ?? data['thumbnailUrl'] ?? '',
    };
    final messageText = caption != null && caption.isNotEmpty
        ? caption
        : 'Đã chia sẻ một video';

    final key = _deliveryKey([
      senderId,
      receiverId,
      'video',
      videoId,
      caption ?? '',
      isGroup,
    ]);
    await _deliver(
      key,
      senderId,
      {
        'message': messageText,
        'type': 'video_share',
        'metadata': canonicalMetadata,
      },
      (attempt) async {
        if (isGroup) {
          await GroupChatRepository(_firestore, currentUid: _currentUid).send(
            groupId: receiverId,
            senderId: senderId,
            text: attempt.payload['message'] as String,
            type: 'video_share',
            metadata: attempt.payload['metadata'] as Map<String, dynamic>,
            messageId: attempt.id,
          );
        } else {
          // Gửi vào Realtime Database cho 1-1
          await _sendDirect(
            senderId: senderId,
            receiverId: receiverId,
            message: attempt.payload['message'] as String,
            type: 'video_share',
            metadata: attempt.payload['metadata'] as Map<String, dynamic>,
            messageId: attempt.id,
            retry: attempt.attempts++ > 0,
          );
        }
      },
    );
  }

  /// Stream danh sách tin nhắn trong một cuộc trò chuyện
  Stream<List<ChatMessageModel>> watchMessages(String roomId) {
    if (roomId.trim().isEmpty) {
      return Stream.value([]);
    }
    return _session
        .watch(
          () => _database
              .ref('Chats')
              .child(roomId)
              .orderByChild('timestamp')
              .limitToLast(40)
              .onValue,
          peerId: _session.peerForRoom(roomId),
        )
        .map((event) {
          final snapshot = event.snapshot;
          if (!snapshot.exists || snapshot.value == null) {
            return [];
          }

          final List<ChatMessageModel> messages = [];
          try {
            final data = snapshot.value as Map<dynamic, dynamic>;
            data.forEach((key, val) {
              if (val is Map) {
                messages.add(ChatMessageModel.fromMap(val, id: key.toString()));
              }
            });
          } catch (e) {
            debugPrint("Error parsing messages: $e");
          }

          // Sắp xếp theo timestamp tăng dần để hiển thị từ cũ đến mới
          messages.sort((a, b) => a.timestamp.compareTo(b.timestamp));
          return messages;
        });
  }

  /// Stream danh sách cuộc trò chuyện của một user từ Realtime Database
  Stream<List<Map<String, dynamic>>> watchChatList(String userId) {
    if (userId.trim().isEmpty) {
      return Stream.value([]);
    }
    if (!chatSessionMatchesUser(
      userId,
      FirebaseAuth.instance.currentUser?.uid,
    )) {
      return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
    }
    return _session
        .watch(
          () => _database
              .ref('ChatList')
              .child(userId)
              .orderByChild('timestamp')
              .limitToLast(100)
              .onValue,
        )
        .map((event) {
          final snapshot = event.snapshot;
          if (!snapshot.exists || snapshot.value == null) {
            return [];
          }

          final List<Map<String, dynamic>> list = [];
          try {
            final data = snapshot.value as Map<dynamic, dynamic>;
            data.forEach((key, val) {
              if (val is Map) {
                final timestampVal =
                    val['timestamp'] ?? val['lastTimestamp'] ?? 0;
                final int timestamp = timestampVal is num
                    ? timestampVal.toInt()
                    : (int.tryParse(timestampVal.toString()) ?? 0);

                list.add({
                  'userId': key.toString(),
                  'lastMessage': val['lastMessage'] as String? ?? '',
                  'timestamp': timestamp,
                  'isPinned': val['isPinned'] ?? false,
                  'isRead': val['isRead'] != false,
                  'isMuted': val['isMuted'] == true,
                  'isStarred': val['isStarred'] == true,
                });
              }
            });
          } catch (e) {
            debugPrint("Error parsing chat list: $e");
          }

          // Sắp xếp cuộc trò chuyện có tin nhắn mới nhất lên đầu
          list.sort((a, b) => b['timestamp'].compareTo(a['timestamp']));
          return list;
        });
  }

  /// Stream danh sách các nhóm chat từ Firestore mà user tham gia
  Stream<List<Map<String, dynamic>>> watchGroupChats(String userId) {
    if (!chatSessionMatchesUser(
      userId,
      FirebaseAuth.instance.currentUser?.uid,
    )) {
      return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
    }
    return _firestore
        .collection('chats')
        .where('isGroup', isEqualTo: true)
        .where('memberIds', arrayContains: userId)
        .limit(100)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs.map((doc) {
            final data = doc.data();
            final lastMsgAt = data['lastMessageAt'] as Timestamp?;
            return {
              'chatId': doc.id,
              'title': data['groupName'] ?? 'Nhóm',
              'avatarUrl': data['avatarUrl'] ?? '',
              'lastMessage': data['lastMessage'] ?? '',
              'timestamp': lastMsgAt?.millisecondsSinceEpoch ?? 0,
              'isGroup': true,
              'closed': data['closed'] == true,
              'isPinned': (data['pinnedBy'] as Map?)?[userId] == true,
              'memberIds': List<String>.from(data['memberIds'] ?? []),
            };
          }).toList();
        });
  }

  /// Cập nhật trạng thái hoạt động (presence) của user hiện tại
  Future<void> updatePresence(String userId, bool online) async {
    if (userId.trim().isEmpty) return;
    try {
      await _session.renew();
      final statusRef = _database.ref('status').child(userId);

      final Map<String, dynamic> offlineStatus = {
        'online': false,
        'lastActive': ServerValue.timestamp,
      };

      if (online) {
        final Map<String, dynamic> onlineStatus = {
          'online': true,
          'lastActive': ServerValue.timestamp,
        };

        // Tự động set offline khi ngắt kết nối
        await statusRef.onDisconnect().set(offlineStatus);
        await statusRef.set(onlineStatus);
      } else {
        await statusRef.set(offlineStatus);
      }
    } catch (e) {
      // Log lỗi và bỏ qua để tránh gây crash app khi Firebase chưa được cấp quyền đầy đủ
      debugPrint("Firebase Database presence error: $e");
    }
  }

  /// Khởi tạo listener tự động đồng bộ kết nối mạng
  void setupPresenceAutomation(String userId) {
    if (userId.trim().isEmpty) return;
    // Theo dõi trạng thái kết nối mạng của Firebase
    _database
        .ref('.info/connected')
        .onValue
        .listen(
          (event) {
            try {
              final connected = event.snapshot.value as bool? ?? false;
              if (connected) {
                updatePresence(userId, true);
              }
            } catch (e) {
              debugPrint("Error in presence connection listener: $e");
            }
          },
          onError: (e) {
            debugPrint("Presence connection stream error: $e");
          },
        );
  }

  /// Stream kiểm tra online status của một user cụ thể
  Stream<bool> watchUserOnlineStatus(String userId) {
    if (userId.trim().isEmpty) {
      return Stream.value(false);
    }
    return _session
        .watch(
          () => _database.ref('status').child(userId).child('online').onValue,
          peerId: userId,
        )
        .map((event) {
          final val = event.snapshot.value;
          if (val is bool) return val;
          if (val is String) return val.toLowerCase() == 'true';
          if (val is num) return val == 1;
          return false;
        });
  }

  /// Stream danh sách thông báo của user từ Realtime Database
  Stream<List<NotificationModel>> watchNotifications(String userId) {
    if (userId.trim().isEmpty) {
      return Stream.value([]);
    }
    if (!chatSessionMatchesUser(userId, _currentUid())) {
      return Stream.error(StateError('Phiên đăng nhập đã thay đổi.'));
    }
    return _session
        .watch(
          () => _database
              .ref('Notifications')
              .child(userId)
              .orderByChild('timestamp')
              .limitToLast(100)
              .onValue,
        )
        .map((event) {
          final snapshot = event.snapshot;
          if (!snapshot.exists || snapshot.value == null) {
            return [];
          }

          _requireSender(userId);
          return NotificationModel.parseSnapshot(snapshot.value);
        });
  }

  Future<void> markNotificationRead(
    String userId,
    String notificationId,
  ) async {
    _requireSender(userId);
    if (notificationId.isEmpty ||
        notificationId.length > 768 ||
        RegExp(r'[.#$\[\]/]').hasMatch(notificationId)) {
      throw ArgumentError('Mã thông báo không hợp lệ.');
    }
    await _session.renew();
    _requireSender(userId);
    await _database
        .ref('Notifications/$userId/$notificationId/isRead')
        .set(true);
  }

  // ============================================================
  // TYPING INDICATOR
  // ============================================================

  /// Cập nhật trạng thái đang nhập của user trong room
  Future<void> setTyping({
    required String roomId,
    required String userId,
    required bool isTyping,
  }) async {
    try {
      _requireSender(userId);
      _session.peerForRoom(roomId);
      final ref = _database.ref('typing/$roomId/$userId');
      if (isTyping) {
        await ref.set({'isTyping': true, 'timestamp': ServerValue.timestamp});
      } else {
        await ref.remove();
      }
    } catch (e) {
      debugPrint('setTyping error: $e');
    }
  }

  /// Stream theo dõi trạng thái đang nhập của người khác trong room
  Stream<bool> watchTyping(String roomId, String otherUserId) {
    if (roomId.isEmpty || otherUserId.isEmpty) return Stream.value(false);
    return _session
        .watch(
          () => _database.ref('typing/$roomId/$otherUserId/isTyping').onValue,
          peerId: otherUserId,
        )
        .map((event) {
          final val = event.snapshot.value;
          if (val is bool) return val;
          if (val is String) return val.toLowerCase() == 'true';
          if (val is num) return val != 0;
          return false;
        });
  }

  // ============================================================
  // READ RECEIPT (SEEN STATUS)
  // ============================================================

  /// Đánh dấu đã xem tất cả tin nhắn từ người khác trong room
  Future<void> markMessagesAsSeen({
    required String roomId,
    required String viewerId,
    required String otherUserId,
  }) {
    final key = (roomId, viewerId, otherUserId);
    final active = _readReceipts[key];
    if (active != null) {
      _readAgain.add(key);
      return active;
    }
    final pending =
        (() async {
          do {
            _readAgain.remove(key);
            await _markMessagesAsSeenOnce(
              roomId: roomId,
              viewerId: viewerId,
              otherUserId: otherUserId,
            );
          } while (_readAgain.remove(key) && _currentUid() == viewerId);
        })().whenComplete(() {
          _readReceipts.remove(key);
          _readAgain.remove(key);
        });
    _readReceipts[key] = pending;
    return pending;
  }

  Future<void> _markMessagesAsSeenOnce({
    required String roomId,
    required String viewerId,
    required String otherUserId,
  }) async {
    try {
      _requireSender(viewerId);
      if (roomId != getRoomId(viewerId, otherUserId) ||
          viewerId == otherUserId) {
        throw StateError('Cuộc trò chuyện không khớp tài khoản.');
      }
      await _session.renew(otherUserId);
      _requireSender(viewerId);
      final snap = await _database
          .ref('Chats/$roomId')
          .orderByChild('timestamp')
          .limitToLast(40)
          .get();
      _requireSender(viewerId);
      if (!snap.exists || snap.value == null) return;

      final data = snap.value as Map<dynamic, dynamic>;
      final Map<String, dynamic> updates = {};

      data.forEach((key, val) {
        if (val is Map) {
          final senderId = val['senderId'] as String? ?? '';
          final seenBy = val['seenBy'] as Map? ?? {};
          // Chỉ đánh dấu tin nhắn từ người khác, chưa được đọc
          if (senderId == otherUserId && !seenBy.containsKey(viewerId)) {
            updates['Chats/$roomId/$key/seenBy/$viewerId'] =
                ServerValue.timestamp;
          }
        }
      });

      if (updates.isNotEmpty) {
        _requireSender(viewerId);
        await _database.ref().update(updates);
      }
      // Preview reads are permitted only through the bounded owner query.
      // A transaction at the individual preview requires a forbidden read.
      // The existing parent ACK write rule is the compare-and-set guard:
      // every metadata field must still match and the latest message must
      // already contain this viewer's receipt. Never write the isRead leaf,
      // whose broader owner permission would lose the stale-message guard.
      final viewedIds = data.keys.map((key) => key.toString()).toSet();
      for (var attempt = 0; attempt < 2; attempt++) {
        _requireSender(viewerId);
        final previews = await _database
            .ref('ChatList/$viewerId')
            .orderByChild('timestamp')
            .limitToLast(100)
            .get();
        _requireSender(viewerId);
        final values = previews.value;
        final current = values is Map ? values[otherUserId] : null;
        final preview = readPreviewForMessages(current, viewedIds);
        if (preview == null || (current is Map && current['isRead'] == true)) {
          return;
        }
        try {
          await _database.ref('ChatList/$viewerId/$otherUserId').set(preview);
          return;
        } on FirebaseException catch (error) {
          if (attempt != 0 || error.code != 'permission-denied') rethrow;
          // A new message or pin may have won the guarded write. Re-read once;
          // a new unviewed ID is left unread. Real revocation still propagates.
          await _session.renew(otherUserId);
        }
      }
    } catch (e) {
      debugPrint('markMessagesAsSeen error: $e');
    }
  }

  /// Bật/Tắt ghim cuộc trò chuyện (Hỗ trợ cả Group và 1-1)
  Future<void> updateDirectPreference({
    required String viewerId,
    required String peerId,
    required String field,
    required bool value,
  }) async {
    if (_currentUid() != viewerId ||
        viewerId == peerId ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(peerId) ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(viewerId) ||
        field != 'isPinned')
      throw StateError('Phiên hoặc tùy chọn hội thoại không hợp lệ.');
    await _database.ref('ChatList/$viewerId/$peerId').update({field: value});
    if (_currentUid() != viewerId)
      throw StateError('Phiên đăng nhập đã thay đổi.');
  }

  Future<void> togglePin({
    required String chatId,
    required bool isPinned,
    required bool isGroup,
    String? currentUid,
    String? otherUid,
  }) async {
    try {
      if (isGroup) {
        if (currentUid == null) throw StateError('Cần đăng nhập.');
        // Cập nhật ghim cho nhóm (Firestore)
        await _firestore.collection('chats').doc(chatId).update({
          'pinnedBy.$currentUid': isPinned,
        });
      } else if (currentUid != null && otherUid != null) {
        // Cập nhật ghim cho chat 1-1 (Realtime Database)
        await _database
            .ref('ChatList')
            .child(currentUid)
            .child(otherUid)
            .update({'isPinned': isPinned});
      }
    } catch (e) {
      debugPrint('togglePin error: $e');
      rethrow;
    }
  }
}
