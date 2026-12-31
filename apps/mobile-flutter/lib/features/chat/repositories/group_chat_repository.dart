import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:collection/collection.dart';
import '../models/group_ownership.dart';

class GroupChatRepository {
  GroupChatRepository(this.firestore, {String? Function()? currentUid})
    : _currentUid =
          currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);
  final FirebaseFirestore firestore;
  final String? Function() _currentUid;

  String _session([String? claimed]) {
    final uid = _currentUid();
    if (uid == null || (claimed != null && claimed != uid)) {
      throw StateError('Phiên đăng nhập đã thay đổi.');
    }
    return uid;
  }

  List<String> _members(Map<String, dynamic> data) {
    final raw = data['memberIds'];
    if (raw is! List ||
        raw.any((value) => value is! String || value.isEmpty) ||
        raw.toSet().length != raw.length) {
      throw StateError('Danh sách thành viên không hợp lệ.');
    }
    return raw.cast<String>();
  }

  // Approved candidate6c9fe948 is active, verified by the host receipt
  // 2026-12-25T11:03:05Z. Keep the explicit override for compatible rollback.
  // createdBy remains immutable; ownerId is the current owner.
  static const ownershipTransferEnabled = bool.fromEnvironment(
    'VIFARM_GROUP_OWNERSHIP_TRANSFER',
    defaultValue: true,
  );

  Future<void> transferOwnership(
    String groupId, {
    required String expectedOwnerId,
    required String recipientId,
    required List<String> expectedMemberIds,
    int expectedRevision = 0,
  }) async {
    final uid = _session(expectedOwnerId);
    if (recipientId.isEmpty || recipientId == uid) {
      throw StateError('Hãy chọn một thành viên khác nhận quyền chủ nhóm.');
    }
    final group = firestore.collection('chats').doc(groupId);
    await firestore.runTransaction((transaction) async {
      final data = (await transaction.get(group)).data();
      _session(uid);
      if (data == null || data['closed'] == true) {
        throw StateError('Nhóm không còn hoạt động.');
      }
      final members = _members(data);
      final revision = groupOwnershipRevision(data);
      if (groupOwnerId(data) != expectedOwnerId ||
          revision == null ||
          revision != expectedRevision ||
          data['createdBy'] is! String ||
          (data['createdBy'] as String).isEmpty ||
          !members.contains(uid) ||
          !members.contains(recipientId) ||
          !const SetEquality<String>().equals(
            members.toSet(),
            expectedMemberIds.toSet(),
          )) {
        throw StateError('Chủ nhóm hoặc thành viên đã thay đổi. Hãy tải lại.');
      }
      // Keep original creation provenance, members and messages intact. The
      // revision also rejects old commands after ownership moves A -> B -> A.
      transaction.update(group, {
        'ownerId': recipientId,
        'ownershipRevision': revision + 1,
      });
    });
  }

  Future<void> markSeen(
    String groupId,
    String viewerId,
    Iterable<String> messageIds,
  ) async {
    final uid = _session(viewerId);
    final ids = messageIds.toSet().take(100).toList();
    if (ids.isEmpty) return;
    final at = DateTime.now().millisecondsSinceEpoch;
    final group = firestore.collection('chats').doc(groupId);
    await firestore.runTransaction((transaction) async {
      final data = (await transaction.get(group)).data();
      _session(uid);
      if (data == null ||
          data['closed'] == true ||
          !_members(data).contains(uid)) {
        throw StateError('Không còn quyền xác nhận đã đọc trong nhóm.');
      }
      final unread = <DocumentReference<Map<String, dynamic>>>[];
      for (final id in ids) {
        final ref = group.collection('messages').doc(id);
        final message = (await transaction.get(ref)).data();
        if (message == null) continue;
        final seenBy = message['seenBy'];
        if (seenBy != null && seenBy is! Map)
          throw StateError('Trạng thái đã đọc không hợp lệ.');
        if (seenBy is! Map || !seenBy.containsKey(uid)) unread.add(ref);
      }
      _session(uid);
      for (final ref in unread) {
        transaction.update(ref, {'seenBy.$uid': at});
      }
    });
  }

  Future<void> send({
    required String groupId,
    required String senderId,
    required String text,
    String type = 'text',
    Map<String, dynamic>? metadata,
    String? messageId,
  }) async {
    if (text.trim().isEmpty || text.length > 4000) {
      throw ArgumentError('Tin nhắn phải có từ 1 đến 4000 ký tự.');
    }
    final group = firestore.collection('chats').doc(groupId);
    final uid = _session(senderId);
    if (messageId != null &&
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(messageId)) {
      throw ArgumentError('Mã tin nhắn không hợp lệ.');
    }
    final message = group.collection('messages').doc(messageId);
    await firestore.runTransaction((transaction) async {
      final data = (await transaction.get(group)).data();
      _session(uid);
      if (data == null ||
          data['closed'] == true ||
          !_members(data).contains(uid)) {
        throw StateError('Không còn quyền gửi tin nhắn trong nhóm.');
      }
      if (messageId != null) {
        final existing = (await transaction.get(message)).data();
        _session(uid);
        if (existing != null) {
          if (existing['senderId'] != senderId ||
              existing['message'] != text ||
              existing['type'] != type ||
              !const DeepCollectionEquality().equals(
                existing['metadata'],
                metadata,
              )) {
            throw StateError('Mã tin nhắn đã có nội dung khác.');
          }
          return;
        }
      }
      transaction.set(message, {
        'senderId': senderId,
        'message': text,
        'type': type,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'metadata': ?metadata,
      });
      transaction.update(group, {
        'lastMessage': text,
        'lastMessageAt': FieldValue.serverTimestamp(),
      });
    });
  }

  Future<void> changeMembers(
    String groupId,
    List<String> ids, {
    required bool add,
  }) async {
    final uid = _session();
    final group = firestore.collection('chats').doc(groupId);
    await firestore.runTransaction((transaction) async {
      final snapshot = await transaction.get(group);
      final data = snapshot.data();
      _session(uid);
      if (data == null) throw StateError('Nhóm không còn tồn tại.');
      final members = _members(data);
      final owner = groupOwnerId(data);
      if (data['closed'] == true ||
          owner == null ||
          !members.contains(uid) ||
          (owner != uid &&
              (add || ids.toSet().length != 1 || !ids.contains(uid)))) {
        throw StateError('Không có quyền thay đổi thành viên nhóm.');
      }
      if (ids.any((id) => id.trim().isEmpty))
        throw StateError('Thành viên không hợp lệ.');
      final next = add
          ? {...members, ...ids}.toList()
          : members.where((id) => !ids.contains(id)).toList();
      if (next.isEmpty || next.length > 50 || !next.contains(owner)) {
        throw StateError(
          'Giữ chủ nhóm và tối đa 50 thành viên. Chủ nhóm cần kết thúc nhóm để rời.',
        );
      }
      transaction.update(group, {'memberIds': next});
    });
  }
}
