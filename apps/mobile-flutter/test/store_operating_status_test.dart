import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/store/repositories/store_repository.dart';
import 'package:toptop_flutter/features/store/models/store_model.dart';
import 'support/memory_firestore.dart';

void main() {
  MemoryFirestore store(String state) => MemoryFirestore({
    'stores/farm': {
      'storeId': 'farm',
      'ownerId': 'seller',
      'status': 'approved',
      'operatingStatus': state,
    },
  });
  StoreRepository repository(MemoryFirestore db, [String uid = 'seller']) =>
      StoreRepository(firestore: db, currentUid: () => uid);

  test(
    'draft save rejects a different editor preimage without changing data',
    () async {
      final db = store('active');
      db.documents['stores/farm']!.addAll({
        'status': 'draft',
        'version': 1,
        'storeName': 'Tên trước',
      });
      final before = StoreModel.fromMap(db.documents['stores/farm']!, 'farm');
      db.documents['stores/farm']!['storeName'] = 'Tên mới hơn';
      await expectLater(
        repository(db).saveStoreDraft(before, expected: before),
        throwsStateError,
      );
      expect(db.commits, 0);
      expect(db.documents['stores/farm']!['storeName'], 'Tên mới hơn');
    },
  );

  test(
    'public info edit rejects stale fields and retains verification metadata',
    () async {
      final db = store('active');
      db.documents['stores/farm']!.addAll({
        'storeName': 'Tên mới',
        'verificationDocs': ['opaque'],
        'version': 3,
      });
      await expectLater(
        repository(db).updateStoreSettings(
          'farm',
          {'storeName': 'Tên cũ sửa'},
          expected: {'storeName': 'Tên cũ'},
        ),
        throwsStateError,
      );
      expect(db.commits, 0);
      await repository(db).updateStoreSettings(
        'farm',
        {'storeName': 'Tên công khai'},
        expected: {'storeName': 'Tên mới'},
      );
      expect(db.documents['stores/farm']!['verificationDocs'], ['opaque']);
      expect(db.documents['stores/farm']!['version'], 3);
      expect(db.documents['stores/farm']!['searchPrefixes'], contains('ten'));
      expect(db.documents['stores/farm']!['status'], 'approved');
    },
  );
  test(
    'public info empty patch is a no-op and malformed phone is rejected',
    () async {
      final db = store('active');
      await repository(db).updateStoreSettings('farm', {});
      expect(db.commits, 0);
      await expectLater(
        repository(db).updateStoreSettings('farm', {'phone': 'not-a-phone'}),
        throwsStateError,
      );
      expect(db.commits, 0);
    },
  );
  test('public info edit cannot reopen an administrative suspension', () async {
    final db = store('suspended');
    await expectLater(
      repository(
        db,
      ).updateStoreSettings('farm', {'storeName': 'Tên công khai'}),
      throwsStateError,
    );
    expect(db.commits, 0);
  });

  test('owner can close and reopen an approved store', () async {
    final db = store('active');
    final repo = repository(db);
    await repo.updateStoreSettings('farm', {'operatingStatus': 'closed'});
    expect(db.documents['stores/farm']!['operatingStatus'], 'closed');
    await repo.updateStoreSettings('farm', {'operatingStatus': 'active'});
    expect(db.documents['stores/farm']!['operatingStatus'], 'active');
  });

  test('owner cannot self-suspend or reopen an admin suspension', () async {
    final active = store('active');
    await expectLater(
      repository(
        active,
      ).updateStoreSettings('farm', {'operatingStatus': 'suspended'}),
      throwsStateError,
    );
    expect(active.commits, 0);
    final suspended = store('suspended');
    await expectLater(
      repository(
        suspended,
      ).updateStoreSettings('farm', {'operatingStatus': 'active'}),
      throwsStateError,
    );
    expect(suspended.commits, 0);
  });

  test(
    'outsider, unapproved and changed sessions cannot update a store',
    () async {
      final db = store('active');
      await expectLater(
        repository(
          db,
          'outsider',
        ).updateStoreSettings('farm', {'operatingStatus': 'closed'}),
        throwsStateError,
      );
      db.documents['stores/farm']!['status'] = 'pending';
      await expectLater(
        repository(
          db,
        ).updateStoreSettings('farm', {'operatingStatus': 'closed'}),
        throwsStateError,
      );
      expect(db.commits, 0);
      db.documents['stores/farm']!['status'] = 'approved';
      var reads = 0;
      final changed = StoreRepository(
        firestore: db,
        currentUid: () => reads++ == 0 ? 'seller' : null,
      );
      await expectLater(
        changed.updateStoreSettings('farm', {'operatingStatus': 'closed'}),
        throwsStateError,
      );
      expect(db.commits, 0);
    },
  );
}
