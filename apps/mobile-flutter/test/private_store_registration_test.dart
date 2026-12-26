import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:toptop_flutter/core/services/application_api.dart';
import 'package:toptop_flutter/features/store/models/store_model.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';
import 'support/memory_firestore.dart';

class RegistrationApi extends ApplicationApi {
  bool atomic = true;
  final calls = <({String path, Map<String, dynamic> body})>[];
  @override
  Future<Map<String, dynamic>> get(String path) async => {
    'capabilities': {'atomicStoreDraft': atomic},
  };
  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls.add((path: path, body: body));
    return {
      'documentId': 'opaque-document',
      'storeId': 'farm',
      'version': 2,
      'saved': true,
      'draftContractVersion': 2,
    };
  }
}

void main() {
  StoreModel model() => StoreModel.fromMap({
    'storeId': 'farm',
    'ownerId': 'seller',
    'status': 'draft',
    'version': 1,
    'storeType': 'business',
    'businessSubtype': 'coop',
    'storeName': 'QA Farm',
    'contactName': 'QA seller',
    'phone': '0900000000',
    'address': 'QA Address',
    'region': 'QA Province',
    'targetCategories': ['fruit'],
    'fulfillmentMethods': ['pickup'],
    'verificationDocs': ['opaque-document'],
    'taxCode': 'PRIVATE-TAX',
    'representative': 'PRIVATE-PERSON',
  }, 'farm');

  test(
    'atomic draft sends both preimages in one API call and rejects obsolete API before writing',
    () async {
      final api = RegistrationApi(), db = MemoryFirestore({});
      final repository = StoreRepository(
        firestore: db,
        currentUid: () => 'seller',
        api: api,
      );
      final private = {
        'documentIds': <String>[],
        'taxCode': '',
        'representative': '',
      };
      await repository.saveRegistrationDraft(
        model(),
        expected: model(),
        expectedPrivate: private,
      );
      expect(api.calls.length, 1);
      expect(api.calls.single.body['expectedPrivate'], private);
      expect(api.calls.single.body.containsKey('expectedProfile'), true);
      expect(api.calls.single.body.containsKey('profile'), true);
      expect(db.commits, 0);
      final oldApi = RegistrationApi()..atomic = false;
      await expectLater(
        StoreRepository(
          firestore: db,
          currentUid: () => 'seller',
          api: oldApi,
        ).saveRegistrationDraft(
          model(),
          expected: model(),
          expectedPrivate: private,
        ),
        throwsStateError,
      );
      expect(oldApi.calls, isEmpty);
      expect(db.commits, 0);
    },
  );

  test(
    'public draft excludes private information and preserves stored review version',
    () async {
      final db = MemoryFirestore({
        'stores/farm': {
          'ownerId': 'seller',
          'status': 'needs_changes',
          'version': 4,
        },
      });
      final repository = StoreRepository(
        firestore: db,
        currentUid: () => 'seller',
        api: RegistrationApi(),
      );
      await expectLater(repository.saveStoreDraft(model()), throwsStateError);
      expect(db.commits, 0);
      await repository.saveStoreDraft(
        StoreModel.fromMap({...model().toMap(), 'version': 4}, 'farm'),
      );
      final data = db.documents['stores/farm']!;
      for (final key in ['taxCode', 'representative', 'verificationDocs']) {
        expect(data.containsKey(key), isFalse);
      }
      expect(data['version'], 4);
    },
  );

  test(
    'submission and private draft send sensitive fields only to authenticated API',
    () async {
      final api = RegistrationApi(), db = MemoryFirestore({});
      final repository = StoreRepository(
        firestore: db,
        currentUid: () => 'seller',
        api: api,
      );
      await repository.savePrivateDraft(model(), 'farm');
      await repository.submitStoreRegistration(model());
      expect(api.calls.last.path, '/v1/stores/farm/registration');
      expect(api.calls.last.body['taxCode'], 'PRIVATE-TAX');
      expect(api.calls.last.body['documentIds'], ['opaque-document']);
      final public = api.calls.last.body['profile'] as Map;
      expect(public.containsKey('taxCode'), isFalse);
      expect(public.containsKey('verificationDocs'), isFalse);
      expect(api.calls.last.body['requestId'], 'registration_v1');
      expect(db.commits, 0);
    },
  );

  test(
    'verification upload returns opaque reference and never invokes public media URL',
    () async {
      final api = RegistrationApi();
      final repository = StoreRepository(
        firestore: MemoryFirestore({}),
        currentUid: () => 'seller',
        api: api,
      );
      final result = await repository.uploadStoreMedia(
        ownerId: 'seller',
        storeId: 'farm',
        requestId: 'retry-stable',
        file: XFile.fromData(
          Uint8List.fromList([255, 216, 255, 0]),
          name: 'private.jpg',
          path: 'private.jpg',
        ),
        type: 'doc',
      );
      expect(result, 'opaque-document');
      expect(api.calls.single.body['requestId'], 'retry-stable');
      expect(api.calls.single.body['mimeType'], 'image/jpeg');
      expect(api.calls.single.body.containsKey('fileName'), isFalse);
      expect(api.calls.single.path, '/v1/stores/farm/documents');
    },
  );

  test(
    'review uses server API; client never writes approval or asserts staff identity',
    () async {
      final api = RegistrationApi(), db = MemoryFirestore({});
      final repository = StoreRepository(
        firestore: db,
        currentUid: () => 'staff',
        api: api,
      );
      await repository.reviewStoreRegistration(
        storeId: 'farm',
        expectedVersion: 2,
        action: 'approved',
        reviewerId: 'staff',
        reviewerName: 'Ignored by server',
        reason: '',
      );
      expect(api.calls.single.path, '/v1/admin/stores/farm/review');
      expect(api.calls.single.body.containsKey('reviewerName'), isFalse);
      expect(api.calls.single.body.containsKey('reviewerId'), isFalse);
      expect(db.commits, 0);
      await expectLater(
        repository.reviewStoreRegistration(
          storeId: 'farm',
          expectedVersion: 2,
          action: 'approved',
          reviewerId: 'another',
          reviewerName: '',
          reason: '',
        ),
        throwsStateError,
      );
    },
  );
}
