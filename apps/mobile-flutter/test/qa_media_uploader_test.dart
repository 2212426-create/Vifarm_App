import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image_picker/image_picker.dart';
import 'package:toptop_flutter/core/services/qa_media_uploader.dart';

void main() {
  test('fixture delivery stays HTTPS without changing upload endpoint or bytes', () async {
    final uploader = QaMediaUploader(
      apiBase: 'http://127.0.0.1:61603',
      deliveryOrigin: 'https://media.vifarm-qa.test',
      token: () async => 'qa-token', currentUid: () => 'qa_seller',
      client: MockClient((r) async => r.method == 'GET'
        ? http.Response('{"qaOnly":true,"projectId":"demo-vifarm-recovery"}', 200)
        : http.Response(jsonEncode({'qaOnly':true,'path':'/qa/media/qa_seller/${'a' * 64}'}), 200)),
    );
    final url = await uploader.upload(XFile.fromData(Uint8List.fromList([1]),name:'test.png',mimeType:'image/png'), maxBytes: 100);
    expect(url, 'https://media.vifarm-qa.test/qa/media/qa_seller/${'a' * 64}');
  });
  test('arbitrary delivery origin is rejected before token or network access', () async {
    final uploader = QaMediaUploader(apiBase:'http://127.0.0.1:61603',deliveryOrigin:'https://example.com',
      client:MockClient((_) async => throw StateError('unexpected network')),
      token:() async => throw StateError('unexpected token'),currentUid:()=> 'qa_seller');
    await expectLater(uploader.upload(XFile.fromData(Uint8List.fromList([1]),name:'test.png'),maxBytes:100),throwsStateError);
  });
  final file = XFile.fromData(
    Uint8List.fromList([1, 2, 3]),
    name: 'qa.png',
    mimeType: 'image/png',
  );
  test(
    'session change while upload is pending hides the previous account URL',
    () async {
      String? uid = 'qa_buyer';
      final uploader = QaMediaUploader(
        apiBase: 'http://127.0.0.1:61603',
        currentUid: () => uid,
        token: () async => 'qa-token',
        client: MockClient((r) async {
          if (r.method == 'GET') {
            return http.Response(
              '{"qaOnly":true,"projectId":"demo-vifarm-recovery"}',
              200,
            );
          }
          uid = 'qa_outsider';
          return http.Response(
            jsonEncode({
              'qaOnly': true,
              'path': '/qa/media/qa_buyer/${'a' * 64}',
            }),
            200,
          );
        }),
      );
      await expectLater(uploader.upload(file, maxBytes: 100), throwsStateError);
    },
  );

  test(
    'temporary upload failure can retry and reports completion only after ACK',
    () async {
      var posts = 0;
      final progress = <double>[];
      final uploader = QaMediaUploader(
        apiBase: 'http://127.0.0.1:61603',
        currentUid: () => 'qa_buyer',
        token: () async => 'qa-token',
        client: MockClient((r) async {
          if (r.method == 'GET') {
            return http.Response(
              '{"qaOnly":true,"projectId":"demo-vifarm-recovery"}',
              200,
            );
          }
          if (++posts == 1) return http.Response('{}', 503);
          return http.Response(
            jsonEncode({
              'qaOnly': true,
              'path': '/qa/media/qa_buyer/${'a' * 64}',
            }),
            200,
          );
        }),
      );
      await expectLater(
        uploader.upload(file, maxBytes: 100, progress: progress.add),
        throwsStateError,
      );
      expect(progress, [0]);
      await uploader.upload(file, maxBytes: 100, progress: progress.add);
      expect(progress, [0, 0, 1]);
    },
  );
  test('live endpoint rejected before request or token access', () async {
    var requests = 0;
    final uploader = QaMediaUploader(
      apiBase: 'http://127.0.0.1:8081',
      client: MockClient((_) async {
        requests++;
        return http.Response('{}', 200);
      }),
      token: () async => throw StateError('token read'),
      currentUid: () => 'qa_buyer',
    );
    await expectLater(uploader.upload(file, maxBytes: 100), throwsStateError);
    expect(requests, 0);
  });
  test('live health identity blocks upload', () async {
    var posts = 0;
    final uploader = QaMediaUploader(
      apiBase: 'http://127.0.0.1:61603',
      client: MockClient((r) async {
        if (r.method == 'POST') posts++;
        return http.Response(
          '{"qaOnly":false,"projectId":"mytiktokclone-f9789"}',
          200,
        );
      }),
      token: () async => 'qa-token',
      currentUid: () => 'qa_buyer',
    );
    await expectLater(uploader.upload(file, maxBytes: 100), throwsStateError);
    expect(posts, 0);
  });
  test(
    'QA upload validates response and reports acknowledged completion',
    () async {
      final progress = <double>[];
      final uploader = QaMediaUploader(
        apiBase: 'http://127.0.0.1:61603',
        client: MockClient((r) async {
          if (r.method == 'GET') {
            return http.Response(
              '{"qaOnly":true,"projectId":"demo-vifarm-recovery"}',
              200,
            );
          }
          expect(r.headers['Authorization'], 'Bearer qa-token');
          expect(jsonDecode(r.body)['mimeType'], 'image/png');
          return http.Response(
            jsonEncode({
              'qaOnly': true,
              'path': '/qa/media/qa_buyer/${'a' * 64}',
            }),
            200,
          );
        }),
        token: () async => 'qa-token',
        currentUid: () => 'qa_buyer',
      );
      expect(
        await uploader.upload(file, maxBytes: 100, progress: progress.add),
        startsWith('http://127.0.0.1:61603/qa/media/'),
      );
      expect(progress, [0, 1]);
    },
  );
}
