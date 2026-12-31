import 'dart:async';
import 'package:firebase_database/firebase_database.dart';
import 'package:cloud_firestore/cloud_firestore.dart' as fs;
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/services/application_api.dart';
import 'package:toptop_flutter/core/services/chat_session.dart';
import 'package:toptop_flutter/features/chat/repositories/chat_repository.dart';
import 'support/memory_firestore.dart';

class Lease extends ChatSession {
  @override
  Future<void> renew([String? peer]) async {}
}

class DeliveryDb extends Fake implements FirebaseDatabase {
  final writes = <Map<String, dynamic>>[];
  bool loseAck = true;
  int keys = 0;
  @override
  DatabaseReference ref([String? path]) => DeliveryRef(this, path ?? '');
}

class DeliveryRef extends Fake implements DatabaseReference {
  DeliveryRef(this.db, this.path);
  final DeliveryDb db;
  @override
  final String path;
  @override
  String? get key => path.split('/').last;
  @override
  DatabaseReference child(String child) => DeliveryRef(db, '$path/$child');
  @override
  DatabaseReference push() => DeliveryRef(db, '$path/key${++db.keys}');
  @override
  Future<void> update(Map<String, Object?> values) async {
    db.writes.add(Map<String, dynamic>.from(values));
    if (db.loseAck) {
      db.loseAck = false;
      throw StateError('remote commit succeeded; ACK lost');
    }
  }
}

class ReceiptApi extends ApplicationApi {
  bool online = false;
  Completer<void>? receiptStarted;
  Completer<void>? receiptRelease;
  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    if (!online) throw StateError('offline');
    if (receiptRelease != null) {
      receiptStarted?.complete();
      await receiptRelease!.future;
    }
    return {'committed': true, 'matches': true};
  }
}

class AckLostFirestore extends MemoryFirestore {
  AckLostFirestore(super.documents, {super.beforeRead});
  bool loseAck = true;
  @override
  Future<T> runTransaction<T>(
    fs.TransactionHandler<T> handler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final result = await super.runTransaction(
      handler,
      timeout: timeout,
      maxAttempts: maxAttempts,
    );
    if (loseAck) {
      loseAck = false;
      throw StateError('committed group message; ACK lost');
    }
    return result;
  }
}

void main() {
  test(
    'account switch during trusted receipt cannot confirm or resend the old delivery',
    () async {
      final db = DeliveryDb();
      final api = ReceiptApi();
      var uid = 'alice';
      final repo = ChatRepository(
        firestore: MemoryFirestore({}),
        database: db,
        api: api,
        session: Lease(),
        currentUid: () => uid,
        messageId: () => 'lateReceipt',
      );
      Future<void> send() => repo.sendMessage(
        senderId: 'alice',
        receiverId: 'bob',
        message: 'Fixture',
      );
      await expectLater(send(), throwsStateError);
      api.online = true;
      api.receiptStarted = Completer<void>();
      api.receiptRelease = Completer<void>();
      final retry = expectLater(send(), throwsStateError);
      await api.receiptStarted!.future;
      uid = 'other';
      api.receiptRelease!.complete();
      await retry;
      expect(db.writes, hasLength(1));
    },
  );

  test(
    'pending group replay rejects membership removal or closing during receipt read',
    () async {
      for (final close in [false, true]) {
        var checking = false;
        final started = Completer<void>(), release = Completer<void>();
        final db = AckLostFirestore(
          {
            'chats/g': {
              'createdBy': 'alice',
              'memberIds': ['alice', 'bob'],
              'closed': false,
            },
          },
          beforeRead: (path) async {
            if (checking && path == 'chats/g') {
              started.complete();
              await release.future;
            }
          },
        );
        final repo = ChatRepository(
          firestore: db,
          database: DeliveryDb(),
          currentUid: () => 'alice',
          messageId: () => 'groupPending',
        );
        Future<void> send() => repo.sendGroupMessage(
          groupId: 'g',
          senderId: 'alice',
          text: 'Fixture',
        );
        await expectLater(send(), throwsStateError);
        final commits = db.commits;
        checking = true;
        final retry = expectLater(send(), throwsStateError);
        await started.future;
        if (close) {
          db.documents['chats/g']!['closed'] = true;
        } else {
          db.documents['chats/g']!['memberIds'] = ['bob'];
        }
        release.complete();
        await retry;
        expect(db.commits, commits);
        expect(
          db.documents.keys.where((k) => k.contains('/messages/')),
          hasLength(1),
        );
      }
    },
  );
  test(
    'legacy repository without journal neither restores IDs nor automatically resends',
    () async {
      final db = DeliveryDb();
      final api = ReceiptApi();
      var uid = 'alice';
      var ids = 0;
      ChatRepository create() => ChatRepository(
        firestore: MemoryFirestore({}),
        database: db,
        session: Lease(),
        api: api,
        currentUid: () => uid,
        messageId: () => 'restart${++ids}',
      );
      final before = create();
      await expectLater(
        before.sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'Fixture',
        ),
        throwsStateError,
      );
      final after = create();
      expect(db.writes.length, 1); // constructing a new runtime does not replay
      uid = 'other';
      await expectLater(
        after.sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'Fixture',
        ),
        throwsStateError,
      );
      expect(db.writes.length, 1);
      uid = 'alice';
      api.online = true;
      // An explicit send in a fresh runtime is a new action, not a recovered retry.
      await after.sendMessage(
        senderId: 'alice',
        receiverId: 'bob',
        message: 'Fixture',
      );
      expect(db.writes.length, 2);
      expect(ids, 2);
      expect(db.writes[0].keys.any((k) => k.endsWith('/restart1')), true);
      expect(db.writes[1].keys.any((k) => k.endsWith('/restart2')), true);
    },
  );
  test(
    'retry after lost ACK reuses committed message and does not reset preview',
    () async {
      final db = DeliveryDb();
      final api = ReceiptApi();
      var id = 0;
      final repo = ChatRepository(
        firestore: MemoryFirestore({}),
        database: db,
        session: Lease(),
        api: api,
        currentUid: () => 'alice',
        messageId: () => 'stable${++id}',
      );
      Future<void> send() => repo.sendMessage(
        senderId: 'alice',
        receiverId: 'bob',
        message: 'Fixture',
      );
      await expectLater(send(), throwsStateError);
      expect(db.writes, hasLength(1));
      api.online = true;
      await send();
      expect(db.writes, hasLength(1));
      expect(id, 1);
    },
  );
  test(
    'account change cannot confirm or resend another account pending message',
    () async {
      final db = DeliveryDb();
      var uid = 'alice';
      final api = ReceiptApi();
      final repo = ChatRepository(
        firestore: MemoryFirestore({}),
        database: db,
        session: Lease(),
        api: api,
        currentUid: () => uid,
        messageId: () => 'stable',
      );
      await expectLater(
        repo.sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'Fixture',
        ),
        throwsStateError,
      );
      uid = 'other';
      api.online = true;
      await expectLater(
        repo.sendMessage(
          senderId: 'alice',
          receiverId: 'bob',
          message: 'Fixture',
        ),
        throwsStateError,
      );
      expect(db.writes, hasLength(1));
    },
  );
  test(
    'group retry keeps stable ID, preserves newer preview and rechecks membership',
    () async {
      final db = AckLostFirestore({
        'chats/g': {
          'createdBy': 'alice',
          'memberIds': ['alice', 'bob'],
          'closed': false,
        },
      });
      var ids = 0;
      final repo = ChatRepository(
        firestore: db,
        database: DeliveryDb(),
        currentUid: () => 'alice',
        messageId: () => 'stable${++ids}',
      );
      Future<void> send() => repo.sendGroupMessage(
        groupId: 'g',
        senderId: 'alice',
        text: 'Fixture',
      );
      await expectLater(send(), throwsStateError);
      db.documents['chats/g']!['lastMessage'] = 'Later';
      db.documents['chats/g']!['memberIds'] = ['bob'];
      await expectLater(send(), throwsStateError);
      db.documents['chats/g']!['memberIds'] = ['alice', 'bob'];
      await send();
      expect(ids, 1);
      expect(db.documents['chats/g']!['lastMessage'], 'Later');
      expect(
        db.documents.keys.where((p) => p.contains('/messages/')),
        hasLength(1),
      );
    },
  );
}
