import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Bounded receipt identifiers only: no message body, token, or automatic send.
/// Persist before dispatch; remove only after the repository confirms delivery.
class PendingDeliveryIds {
  final Future<SharedPreferences> Function() _preferences;
  Future<void> _tail = Future.value();
  PendingDeliveryIds({Future<SharedPreferences> Function()? preferences})
    : _preferences = preferences ?? SharedPreferences.getInstance;

  String fingerprint(String intent) =>
      sha256.convert(utf8.encode(intent)).toString();

  Future<T> _serial<T>(Future<T> Function() action) {
    final next = _tail.then((_) => action());
    _tail = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  String _key(String uid) {
    if (uid.isEmpty || uid.contains('/')) throw StateError('UID không hợp lệ.');
    return 'vifarm.pending-delivery-ids.v1.$uid';
  }

  Map<String, String> _read(SharedPreferences prefs, String key) {
    final raw = prefs.getString(key);
    if (raw == null) return {};
    final value = jsonDecode(raw);
    if (value is! Map ||
        value.length > 100 ||
        value.entries.any(
          (e) =>
              e.key is! String ||
              !RegExp(r'^[a-f0-9]{64}$').hasMatch(e.key as String) ||
              e.value is! String ||
              !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(e.value as String),
        )) {
      throw StateError('Bộ nhớ xác nhận gửi tin không hợp lệ.');
    }
    return Map<String, String>.from(value);
  }

  Future<({String id, bool resumed})> reserve(
    String uid,
    String intent,
    String candidate,
  ) => _serial(() async {
    final key = _key(uid), digest = fingerprint(intent);
    final prefs = await _preferences();
    // The legacy preference API mutates its cache before the platform ACK.
    // Reload durable state so failed saves/removes cannot masquerade as ACKs.
    await prefs.reload();
    final ids = _read(prefs, key);
    final existing = ids[digest];
    if (existing != null) return (id: existing, resumed: true);
    if (ids.length >= 100 ||
        !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(candidate)) {
      throw StateError(
        'Hãy xác nhận các tin nhắn đang chờ trước khi gửi thêm.',
      );
    }
    ids[digest] = candidate;
    if (!await prefs.setString(key, jsonEncode(ids))) {
      throw StateError('Không lưu được mã xác nhận gửi tin.');
    }
    return (id: candidate, resumed: false);
  });

  Future<void> complete(String uid, String intent, String expectedId) =>
      _serial(() async {
        final key = _key(uid), digest = fingerprint(intent);
        final prefs = await _preferences();
        await prefs.reload();
        final ids = _read(prefs, key);
        if (ids[digest] != expectedId) return;
        ids.remove(digest);
        final saved = ids.isEmpty
            ? await prefs.remove(key)
            : await prefs.setString(key, jsonEncode(ids));
        if (!saved) throw StateError('Không cập nhật được xác nhận gửi tin.');
      });
}
