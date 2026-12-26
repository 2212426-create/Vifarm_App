import '../../auth/providers/auth_provider.dart';
import 'dart:async';
import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/providers/firebase_providers.dart';
import '../../auth/models/profile_model.dart';
import '../../profile/providers/profile_provider.dart';
import '../models/chat_message_model.dart';
import '../models/notification_model.dart';
import '../repositories/chat_repository.dart';
import '../models/chat_read_state.dart';
import '../repositories/pending_delivery_ids.dart';

final pendingDeliveryIdsProvider = Provider<PendingDeliveryIds>(
  (ref) => PendingDeliveryIds(),
);

/// Provider cho ChatRepository
final chatRepositoryProvider = Provider<ChatRepository>((ref) {
  ref.watch(currentUserProvider.select((user) => user?.uid));
  return ChatRepository(
    firestore: ref.watch(firestoreProvider),
    database: ref.watch(realtimeDbProvider),
    deliveryIds: ref.watch(pendingDeliveryIdsProvider),
  );
});

final chatConnectionProvider = StreamProvider<bool>((ref) {
  return ref
      .watch(realtimeDbProvider)
      .ref('.info/connected')
      .onValue
      .map((event) => event.snapshot.value == true);
});

final groupDetailsProvider = StreamProvider.autoDispose
    .family<Map<String, dynamic>?, String>((ref, groupId) {
      final uid = ref.watch(currentUserProvider.select((user) => user?.uid));
      if (uid == null) return Stream.value(null);
      return ref
          .watch(firestoreProvider)
          .collection('chats')
          .doc(groupId)
          .snapshots(includeMetadataChanges: true)
          .map(
            (snapshot) =>
                snapshot.metadata.isFromCache ? null : snapshot.data(),
          );
    });

// Reuse the canonical profile stream; public_profiles has no writer in this app.
final chatProfileProvider = StreamProvider.autoDispose
    .family<ProfileModel, String>((ref, uid) {
      if (uid.isEmpty) {
        return Stream.value(ProfileModel(userId: '', username: ''));
      }
      return ref
          .watch(profileRepositoryProvider)
          .watchProfile(uid)
          .map(
            (profile) => ProfileModel(
              userId: uid,
              username: profile?.fullname.isNotEmpty == true
                  ? profile!.fullname
                  : (profile?.username ?? ''),
              avatarUrl: profile?.avatarUrl ?? '',
            ),
          );
    });

/// StreamProvider theo dõi danh sách tin nhắn theo Room ID
final chatMessagesProvider = StreamProvider.autoDispose
    .family<List<ChatMessageModel>, String>((ref, roomId) {
      if (ref.watch(currentUserProvider) == null) return Stream.value([]);
      return ref.watch(chatRepositoryProvider).watchMessages(roomId);
    });

/// StreamProvider cho 1-1 chats từ RTDB
final directChatsProvider = StreamProvider<List<Map<String, dynamic>>>((ref) {
  final currentUid = ref.watch(currentUserProvider)?.uid;
  if (currentUid == null) return Stream.value([]);
  return ref.watch(chatRepositoryProvider).watchChatList(currentUid);
});

/// StreamProvider cho Group chats từ Firestore
final groupChatsProvider = StreamProvider<List<Map<String, dynamic>>>((ref) {
  final currentUid = ref.watch(currentUserProvider)?.uid;
  if (currentUid == null) return Stream.value([]);
  return ref.watch(chatRepositoryProvider).watchGroupChats(currentUid);
});

// Only visible Inbox rows subscribe. Changes to seenBy update the badge without
// a global isRead flag, extra writes, or a listener surviving a UID change.
final groupLatestReadProvider = StreamProvider.autoDispose.family<bool, String>(
  (ref, groupId) {
    final uid = ref.watch(currentUserProvider.select((user) => user?.uid));
    if (uid == null) return Stream.value(true);
    return ref
        .watch(firestoreProvider)
        .collection('chats')
        .doc(groupId)
        .collection('messages')
        .orderBy('timestamp', descending: true)
        .limit(1)
        .snapshots()
        .map(
          (snapshot) => groupMessageIsRead(
            snapshot.docs.isEmpty ? null : snapshot.docs.first.data(),
            uid,
          ),
        );
  },
);

/// StreamProvider tổng hợp cả 1-1 và Group chats
final chatConversationsProvider =
    Provider<AsyncValue<List<Map<String, dynamic>>>>((ref) {
      final direct = ref.watch(directChatsProvider);
      final groups = ref.watch(groupChatsProvider);

      if (direct is AsyncError) {
        return AsyncError(direct.error!, direct.stackTrace ?? StackTrace.empty);
      }
      if (groups is AsyncError) {
        return AsyncError(groups.error!, groups.stackTrace ?? StackTrace.empty);
      }
      // A failed source must not be hidden by the other source still loading.
      if (direct is AsyncLoading || groups is AsyncLoading) {
        return const AsyncLoading();
      }

      final list = <Map<String, dynamic>>[
        ...direct.value ?? [],
        ...groups.value ?? [],
      ];

      // Sắp xếp: 1. Pinned lên đầu, 2. Theo timestamp giảm dần
      list.sort((a, b) {
        final p1 = (a['isPinned'] == true) ? 1 : 0;
        final p2 = (b['isPinned'] == true) ? 1 : 0;
        if (p1 != p2) return p2.compareTo(p1);

        final t1 = a['timestamp'] as int? ?? 0;
        final t2 = b['timestamp'] as int? ?? 0;
        return t2.compareTo(t1);
      });

      return AsyncData(list);
    });

/// StreamProvider theo dõi trạng thái online của một user cụ thể
final userOnlineStatusProvider = StreamProvider.autoDispose
    .family<bool, String>((ref, userId) {
      return ref.watch(chatRepositoryProvider).watchUserOnlineStatus(userId);
    });

/// StreamProvider theo dõi trạng thái "đang nhập" trong một room
/// Key = "$roomId|$otherUserId"
final typingStatusProvider = StreamProvider.autoDispose.family<bool, String>((
  ref,
  key,
) {
  final parts = key.split('|');
  if (parts.length != 2) return Stream.value(false);
  final roomId = parts[0];
  final otherUserId = parts[1];
  return ref.watch(chatRepositoryProvider).watchTyping(roomId, otherUserId);
});

/// StreamProvider theo dõi danh sách thông báo của user hiện tại
final notificationsProvider = StreamProvider<List<NotificationModel>>((ref) {
  final currentUid = ref.watch(currentUserProvider)?.uid;

  if (currentUid == null) {
    return Stream.value([]);
  }

  return ref.watch(chatRepositoryProvider).watchNotifications(currentUid);
});

/// Lớp hỗ trợ so sánh sâu danh sách ID để tối ưu hóa Riverpod select
class UserIdsList {
  final List<String> ids;
  UserIdsList(this.ids);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserIdsList &&
          const DeepCollectionEquality().equals(ids, other.ids);

  @override
  int get hashCode => const DeepCollectionEquality().hash(ids);
}

/// Provider trích xuất danh sách User ID từ các cuộc trò chuyện và ngăn chặn rebuild thừa
final chatUserIdsProvider = Provider<List<String>>((ref) {
  final convsAsync = ref.watch(chatConversationsProvider);
  return convsAsync.maybeWhen(
    data: (list) {
      final Set<String> ids = {};
      final currentUid = ref.read(authStateProvider).valueOrNull?.uid;
      for (final c in list) {
        if (c['isGroup'] == true) {
          final members = c['memberIds'] as List<dynamic>? ?? [];
          for (final m in members) {
            if (m is String && m != currentUid) ids.add(m);
          }
        } else {
          final uid = c['userId'] as String?;
          if (uid != null && uid != currentUid) ids.add(uid);
        }
      }
      return ids.toList();
    },
    orElse: () => const <String>[],
  );
});

/// StreamProvider theo dõi danh sách User ID đang Online trong danh sách chat
final activeUsersProvider = StreamProvider<List<String>>((ref) {
  final userIds = ref.watch(chatUserIdsProvider);
  if (userIds.isEmpty) return Stream.value([]);

  final controller = AsyncStreamController<List<String>>();
  final Map<String, bool> onlineStates = {};
  final List<dynamic> subscriptions = [];

  void emitCurrentOnline() {
    final onlineIds = userIds
        .where((uid) => onlineStates[uid] == true)
        .toList();
    if (!controller.isClosed) {
      controller.add(onlineIds);
    }
  }

  for (final uid in userIds) {
    if (uid == 'system_admin') continue;
    final sub = ref
        .watch(chatRepositoryProvider)
        .watchUserOnlineStatus(uid)
        .listen(
          (event) {
            final isOnline = event;
            onlineStates[uid] = isOnline;
            emitCurrentOnline();
          },
          onError: (error) {
            debugPrint("Error listening to online status of $uid: $error");
            onlineStates[uid] = false;
            emitCurrentOnline();
          },
        );
    subscriptions.add(sub);
  }

  // Phát tín hiệu ban đầu
  emitCurrentOnline();

  ref.onDispose(() {
    for (final sub in subscriptions) {
      sub.cancel();
    }
    controller.close();
  });

  return controller.stream;
});

/// FutureProvider lấy hồ sơ của tất cả người dùng trong danh sách chat (Inbox)
final inboxProfilesProvider = FutureProvider<List<ProfileModel>>((ref) async {
  final userIds = ref.watch(chatUserIdsProvider);
  final profiles = <ProfileModel>[];

  for (final id in userIds) {
    if (id == 'system_admin') continue;
    try {
      final p = await ref.read(profileRepositoryProvider).getProfile(id);
      if (p != null) profiles.add(p);
    } catch (_) {}
  }
  return profiles;
});

/// Provider tổng hợp danh sách người dùng có thể thêm vào nhóm (Following + Inbox)
final selectableFriendsProvider = FutureProvider<List<ProfileModel>>((
  ref,
) async {
  final currentUid = ref.watch(currentUserProvider)?.uid ?? '';
  if (currentUid.isEmpty) return [];

  // 1. Lấy danh sách Following
  List<ProfileModel> following = [];
  try {
    following = await ref.read(followingFutureProvider(currentUid).future);
  } catch (_) {
    // Inbox contacts remain usable when legacy following profiles are unavailable.
  }

  // 2. Lấy danh sách từ Inbox
  final inbox = await ref.read(inboxProfilesProvider.future);

  // 3. Hợp nhất và loại bỏ trùng lặp dựa trên userId
  final Map<String, ProfileModel> merged = {};
  for (final p in following) {
    merged[p.userId] = p;
  }
  for (final p in inbox) {
    merged[p.userId] = p;
  }

  return merged.values.toList();
});

class AsyncStreamController<T> {
  final _controller = StreamController<T>.broadcast();
  bool get isClosed => _controller.isClosed;
  Stream<T> get stream => _controller.stream;

  void add(T event) {
    if (!_controller.isClosed) {
      _controller.add(event);
    }
  }

  void close() {
    _controller.close();
  }
}

/// Provider quản lý timestamp thời điểm cuối cùng người dùng xem thông báo
final lastReadNotificationTimestampProvider =
    StateNotifierProvider<LastReadTimestampNotifier, int>((ref) {
      return LastReadTimestampNotifier(ref.watch(currentUserProvider)?.uid);
    });

class LastReadTimestampNotifier extends StateNotifier<int> {
  final String? uid;
  LastReadTimestampNotifier(this.uid) : super(0) {
    if (uid != null) _load();
  }

  String get _key => 'last_read_notification_timestamp_$uid';

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted) state = prefs.getInt(_key) ?? 0;
    } catch (_) {}
  }

  Future<void> updateTimestamp() async {
    if (uid == null || !mounted) return;
    try {
      final now = DateTime.now().millisecondsSinceEpoch;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_key, now);
      if (mounted) state = now;
    } catch (_) {}
  }
}

/// Provider tự động quản lý sự hiện diện (Presence) của người dùng hiện tại
final currentUserPresenceProvider = Provider<void>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return;

  final database = ref.watch(realtimeDbProvider);
  final chatRepo = ref.watch(chatRepositoryProvider);
  final uid = user.uid;

  // Đặt trạng thái online ban đầu
  chatRepo.updatePresence(uid, true);

  // Lắng nghe tự động trạng thái kết nối mạng của Firebase
  final sub = database
      .ref('.info/connected')
      .onValue
      .listen(
        (event) {
          try {
            final connected = event.snapshot.value as bool? ?? false;
            if (connected) {
              chatRepo.updatePresence(uid, true);
            }
          } catch (e) {
            debugPrint("Error in presence connection listener: $e");
          }
        },
        onError: (e) {
          debugPrint("Presence connection stream error: $e");
        },
      );

  ref.onDispose(() {
    sub.cancel();
    // Đặt trạng thái offline khi người dùng logout hoặc ứng dụng dispose
    chatRepo.updatePresence(uid, false);
  });
});
