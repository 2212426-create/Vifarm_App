import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/config/api_endpoint.dart';
import 'package:toptop_flutter/features/video_feed/models/video_access.dart';

void main() {
  test(
    'shared videos cannot bypass active media gate observed in production inventory',
    () {
      final base = <String, dynamic>{
        'authorId': 'owner',
        'status': 'active',
        'isPublic': true,
        'moderationStatus': 'approved',
      };
      expect(videoAccess(base, null), VideoAccess.allowed);
      expect(
        videoAccess({...base, 'mediaState': 'pending_analysis'}, null),
        VideoAccess.moderated,
      );
      expect(
        videoAccess({...base, 'status': null}, null),
        VideoAccess.moderated,
      );
      expect(
        videoAccess({...base, 'isPublic': false}, null),
        VideoAccess.private,
      );
    },
  );
  test('debug local Node transport does not require Firebase Emulator', () {
    for (final host in ['localhost', '127.0.0.1', '10.0.2.2']) {
      expect(
        validatedApiEndpoint(
          'http://$host:8081',
          debugBuild: true,
          allowLocalHttp: true,
        ),
        isNotNull,
      );
    }
  });
  test(
    'local HTTP requires explicit debug opt-in and never permits arbitrary hosts',
    () {
      expect(
        validatedApiEndpoint(
          'http://127.0.0.1:8081',
          debugBuild: false,
          allowLocalHttp: true,
        ),
        isNull,
      );
      expect(
        validatedApiEndpoint(
          'http://127.0.0.1:8081',
          debugBuild: true,
          allowLocalHttp: false,
        ),
        isNull,
      );
      for (final url in [
        'http://example.com',
        'http://127.0.0.1.evil.example',
        'https://user:password@example.com',
        'https://example.com?token=private',
        'https://example.com#secret',
      ]) {
        expect(
          validatedApiEndpoint(url, debugBuild: true, allowLocalHttp: true),
          isNull,
        );
      }
      expect(
        validatedApiEndpoint(
          'https://api.example.com',
          debugBuild: false,
          allowLocalHttp: false,
        ),
        isNotNull,
      );
    },
  );
}
