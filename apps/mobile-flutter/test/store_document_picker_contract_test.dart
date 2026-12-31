import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';

void main() {
  test(
    'private document MIME validation accepts matching PNG/JPEG/PDF bytes',
    () {
      expect(
        verificationDocumentMimeType('identity.png', <int>[
          0x89,
          0x50,
          0x4e,
          0x47,
          0x0d,
          0x0a,
          0x1a,
          0x0a,
        ]),
        'image/png',
      );
      expect(
        verificationDocumentMimeType('identity.jpg', <int>[
          0xff,
          0xd8,
          0xff,
          0xe0,
        ]),
        'image/jpeg',
      );
      expect(
        verificationDocumentMimeType('identity.pdf', <int>[
          0x25,
          0x50,
          0x44,
          0x46,
          0x2d,
        ]),
        'application/pdf',
      );
    },
  );

  test(
    'private document MIME validation rejects extension or signature mismatch',
    () {
      expect(
        () => verificationDocumentMimeType('identity.pdf', <int>[0x89, 0x50]),
        throwsStateError,
      );
      expect(
        () => verificationDocumentMimeType('identity.png', <int>[
          0x25,
          0x50,
          0x44,
          0x46,
          0x2d,
        ]),
        throwsStateError,
      );
    },
  );

  test('private document MIME validation rejects files above 5 MiB', () {
    expect(
      () => verificationDocumentMimeType(
        'large.pdf',
        <int>[0x25, 0x50, 0x44, 0x46, 0x2d] +
            List<int>.filled(5 * 1024 * 1024, 0),
      ),
      throwsStateError,
    );
  });
}
