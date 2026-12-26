import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toptop_flutter/features/chat/repositories/chat_repository.dart';
import 'package:toptop_flutter/features/chat/repositories/pending_delivery_ids.dart';
import 'chat_delivery_retry_test.dart'
    show DeliveryDb, ReceiptApi, Lease, AckLostFirestore;
import 'support/memory_firestore.dart';

class ReceiptPreferences extends Fake implements SharedPreferences {
  final values = <String, String>{};
  final cache = <String, String>{};
  bool rejectSave = false, rejectRemove = false;
  @override
  String? getString(String key) => cache[key];
  @override
  Future<void> reload() async {
    cache
      ..clear()
      ..addAll(values);
  }

  @override
  Future<bool> setString(String key, String value) async {
    cache[key] = value; // SharedPreferences updates cache before platform ACK.
    if (rejectSave) return false;
    values[key] = value;
    return true;
  }

  @override
  Future<bool> remove(String key) async {
    cache.remove(key);
    if (rejectRemove) return false;
    values.remove(key);
    return true;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'lost ACK then fresh repository resumes the persisted ID without another write',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final db = DeliveryDb(), api = ReceiptApi();
      var ids = 0;
      ChatRepository create() => ChatRepository(
        firestore: MemoryFirestore({}),
        database: db,
        api: api,
        session: Lease(),
        currentUid: () => 'alice',
        messageId: () => 'persist${++ids}',
        deliveryIds: PendingDeliveryIds(preferences: () async => prefs),
      );
      await expectLater(
        create().sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'private body',
          metadata: {'a': 1, 'b': 2},
        ),
        throwsStateError,
      );
      final stored = prefs.getKeys().map((key) => prefs.getString(key)).join();
      expect(stored.contains('private body'), false);
      expect(stored.contains('bob'), false);
      final after = create();
      expect(db.writes, hasLength(1)); // constructing a journal never replays
      api.online = true;
      await after.sendMessage(
        senderId: 'alice',
        receiverId: 'bob',
        message: 'private body',
        metadata: {'b': 2, 'a': 1},
      );
      expect(db.writes, hasLength(1));
      expect(prefs.getKeys(), isEmpty);
    },
  );

  test(
    'UID change while loading persisted identifiers prevents dispatch and isolates account keys',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final gate = Completer<SharedPreferences>();
      final db = DeliveryDb();
      var uid = 'alice';
      final repo = ChatRepository(
        firestore: MemoryFirestore({}),
        database: db,
        currentUid: () => uid,
        messageId: () => 'a',
        deliveryIds: PendingDeliveryIds(preferences: () => gate.future),
      );
      final send = expectLater(
        repo.sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'private',
        ),
        throwsStateError,
      );
      uid = 'bob';
      gate.complete(prefs);
      await send;
      expect(db.writes, isEmpty);
      final journal = PendingDeliveryIds(preferences: () async => prefs);
      expect((await journal.reserve('alice', 'intent', 'a')).id, 'a');
      expect((await journal.reserve('bob', 'intent', 'b')).id, 'b');
    },
  );

  test(
    'group restart rechecks removal and preserves later preview when confirming committed ID',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final db = AckLostFirestore({
        'chats/g': {
          'createdBy': 'alice',
          'memberIds': ['alice', 'bob'],
          'closed': false,
        },
      });
      var id = 0;
      ChatRepository create() => ChatRepository(
        firestore: db,
        database: DeliveryDb(),
        currentUid: () => 'alice',
        messageId: () => 'group${++id}',
        deliveryIds: PendingDeliveryIds(preferences: () async => prefs),
      );
      await expectLater(
        create().sendGroupMessage(
          groupId: 'g',
          senderId: 'alice',
          text: 'private group',
        ),
        throwsStateError,
      );
      db.documents['chats/g']!['lastMessage'] = 'Later';
      db.documents['chats/g']!['memberIds'] = ['bob'];
      await expectLater(
        create().sendGroupMessage(
          groupId: 'g',
          senderId: 'alice',
          text: 'private group',
        ),
        throwsStateError,
      );
      db.documents['chats/g']!['memberIds'] = ['alice', 'bob'];
      await create().sendGroupMessage(
        groupId: 'g',
        senderId: 'alice',
        text: 'private group',
      );
      expect(
        db.documents.keys.where((k) => k.contains('/messages/')),
        hasLength(1),
      );
      expect(db.documents['chats/g']!['lastMessage'], 'Later');
      expect(prefs.getKeys(), isEmpty);
    },
  );

  test(
    'journal save failure prevents network write and corrupt identifiers fail closed',
    () async {
      final prefs = ReceiptPreferences()..rejectSave = true;
      final db = DeliveryDb();
      final repo = ChatRepository(
        firestore: MemoryFirestore({}),
        database: db,
        session: Lease(),
        currentUid: () => 'alice',
        messageId: () => 'safe',
        deliveryIds: PendingDeliveryIds(preferences: () async => prefs),
      );
      await expectLater(
        repo.sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'Fixture',
        ),
        throwsStateError,
      );
      expect(db.writes, isEmpty);
      await expectLater(
        repo.sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'Fixture',
        ),
        throwsStateError,
      );
      expect(db.writes, isEmpty);
      prefs.rejectSave = false;
      prefs.values['vifarm.pending-delivery-ids.v1.alice'] = '{broken';
      await expectLater(
        repo.sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'Fixture',
        ),
        throwsFormatException,
      );
      expect(db.writes, isEmpty);
    },
  );

  test(
    'failed local confirmation cleanup remains retryable after server success',
    () async {
      final prefs = ReceiptPreferences()..rejectRemove = true;
      final db = DeliveryDb()..loseAck = false;
      final api = ReceiptApi()..online = true;
      var id = 0;
      ChatRepository create() => ChatRepository(
        firestore: MemoryFirestore({}),
        database: db,
        api: api,
        session: Lease(),
        currentUid: () => 'alice',
        messageId: () => 'cleanup${++id}',
        deliveryIds: PendingDeliveryIds(preferences: () async => prefs),
      );
      await expectLater(
        create().sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'Fixture',
        ),
        throwsStateError,
      );
      expect(db.writes, hasLength(1));
      prefs.rejectRemove = false;
      await create().sendMessage(
        senderId: 'alice',
        receiverId: 'bob',
        message: 'Fixture',
      );
      expect(db.writes, hasLength(1));
      expect(prefs.values, isEmpty);
    },
  );

  test(
    'parallel recipients preserve each ID, completion is conditional and capacity is bounded',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final journal = PendingDeliveryIds(preferences: () async => prefs);
      await Future.wait([
        journal.reserve('alice', 'A', 'one'),
        journal.reserve('alice', 'B', 'two'),
      ]);
      await journal.complete('alice', 'A', 'wrong');
      expect((await journal.reserve('alice', 'A', 'new')).id, 'one');
      await journal.complete('alice', 'A', 'one');
      expect((await journal.reserve('alice', 'B', 'new')).id, 'two');
      for (var i = 0; i < 99; i++) {
        await journal.reserve('alice', 'recipient$i', 'id$i');
      }
      await expectLater(
        journal.reserve('alice', 'overflow', 'extra'),
        throwsStateError,
      );
      final stored =
          jsonDecode(prefs.getString('vifarm.pending-delivery-ids.v1.alice')!)
              as Map;
      expect(stored.length, 100);
    },
  );
}
