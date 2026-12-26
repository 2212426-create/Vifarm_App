import 'dart:async';
import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;
import '../models/session_model.dart';

/// Canonical Web bootstrap reads, independent of SDK listen/persistence state.
/// Uses the same project's Firestore Rules, never an Admin credential or cache.
class SessionDocumentReader {
  const SessionDocumentReader(this.auth, {this.client});
  final FirebaseAuth auth;
  final http.Client? client;

  Future<Map<String, dynamic>?> read(
    String project,
    String collection,
    String uid,
  ) async {
    final path = '$collection/{uid}';
    if (!['users', 'profiles'].contains(collection) ||
        project.isEmpty ||
        uid.isEmpty ||
        uid.contains('/') ||
        auth.currentUser?.uid != uid) {
      throw SessionException('session-changed', 'get', path);
    }
    final user = auth.currentUser!;
    final transport = client ?? http.Client();
    try {
      final token = await user.getIdToken().timeout(const Duration(seconds: 8));
      if (auth.currentUser?.uid != uid) {
        throw SessionException('session-changed', 'get', path);
      }
      final document =
          'projects/$project/databases/(default)/documents/$collection/$uid';
      final response = await transport
          .get(
            Uri.https('firestore.googleapis.com', '/v1/$document'),
            headers: {'Authorization': 'Bearer $token'},
          )
          .timeout(const Duration(seconds: 8));
      if (auth.currentUser?.uid != uid) {
        throw SessionException('session-changed', 'get', path);
      }
      if (response.statusCode == 403) {
        throw SessionException('permission-denied', 'get', path);
      }
      if (response.statusCode == 401) {
        throw SessionException('unauthenticated', 'get', path);
      }
      final body = jsonDecode(response.body);
      if (response.statusCode == 404 &&
          body is Map &&
          body['error'] is Map &&
          body['error']['status'] == 'NOT_FOUND') {
        return null;
      }
      if (response.statusCode != 200 ||
          body is! Map ||
          body['name'] != document ||
          (body['fields'] != null && body['fields'] is! Map)) {
        throw SessionException('unavailable', 'get', path);
      }
      return _fields(body['fields'] as Map? ?? const {});
    } on TimeoutException {
      throw SessionException('unavailable', 'get', path);
    } on http.ClientException {
      throw SessionException('unavailable', 'get', path);
    } on FormatException {
      throw SessionException('unavailable', 'get', path);
    } finally {
      if (client == null) transport.close();
    }
  }

  static Map<String, dynamic> _fields(Map fields) =>
      fields.map((key, value) => MapEntry(key as String, _value(value as Map)));

  static Object? _value(Map value) {
    if (value.containsKey('nullValue')) return null;
    if (value.containsKey('stringValue')) return value['stringValue'];
    if (value.containsKey('booleanValue')) return value['booleanValue'];
    if (value.containsKey('integerValue')) {
      return int.parse(value['integerValue'].toString());
    }
    if (value.containsKey('doubleValue')) {
      return num.parse(value['doubleValue'].toString());
    }
    if (value.containsKey('timestampValue')) return value['timestampValue'];
    if (value['mapValue'] is Map) {
      return _fields(value['mapValue']['fields'] as Map? ?? const {});
    }
    if (value['arrayValue'] is Map) {
      return (value['arrayValue']['values'] as List? ?? const [])
          .map((item) => _value(item as Map))
          .toList();
    }
    throw const FormatException('Unsupported session field');
  }
}
