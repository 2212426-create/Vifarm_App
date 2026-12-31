import 'leased_session_stream.dart';
import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'application_api.dart';

/// Keeps the existing RTDB lease policy. Loss of authorization closes listeners.
class ChatSession {
  ChatSession({
    ApplicationApi? api,
    String? Function()? currentUid,
    Stream<String?> Function()? uidChanges,
  }) : _api = api ?? ApplicationApi(),
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid),
       _uidChanges =
           uidChanges ??
           (() => FirebaseAuth.instance.authStateChanges().map(
             (user) => user?.uid,
           ));
  final ApplicationApi _api;
  final String? Function() _currentUid;
  final Stream<String?> Function() _uidChanges;
  // Multiple listeners (messages, presence, typing) can open together.
  // Share only an in-flight request; completed authorization is never cached.
  final Map<(String?, String?), Future<void>> _renewals = {};
  Future<void> renew([String? peerId]) {
    final uid = _currentUid();
    final peer = peerId == uid ? null : peerId;
    final key = (uid, peer);
    return _renewals.putIfAbsent(key, () async {
      try {
        final body = <String, dynamic>{};
        if (peer != null) body['peerId'] = peer;
        await _api.post('/v1/chat/session', body);
      } finally {
        _renewals.remove(key);
      }
    });
  }

  String peerForRoom(String roomId) {
    final uid = _currentUid();
    if (uid == null) throw StateError('Vui lòng đăng nhập.');
    if (roomId.startsWith('${uid}_')) return roomId.substring(uid.length + 1);
    if (roomId.endsWith('_$uid')) {
      return roomId.substring(0, roomId.length - uid.length - 1);
    }
    throw StateError('Cuộc trò chuyện không thuộc tài khoản này.');
  }

  Stream<T> watch<T>(Stream<T> Function() source, {String? peerId}) =>
      watchLeasedSession(
        source,
        currentUid: _currentUid,
        uidChanges: _uidChanges,
        renew: (peer) => renew(peer),
        peerId: peerId,
      );
}
