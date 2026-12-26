import 'dart:async';
import 'dart:convert';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/chat/repositories/chat_repository.dart';
import 'chat_delivery_retry_test.dart' show Lease;
import 'support/memory_firestore.dart';

class ReadDatabase extends Fake implements FirebaseDatabase {
  final messages = <String, dynamic>{
    'm1': {
      'senderId': 'bob',
      'receiverId': 'alice',
      'message': 'one',
      'timestamp': 1,
    },
  };
  Map<String, dynamic> preview = {
    'id': 'bob',
    'roomId': 'alice_bob',
    'messageId': 'm1',
    'lastMessage': 'one',
    'lastMessageType': 'text',
    'timestamp': 1,
    'isRead': false,
    'isPinned': true,
  };
  Completer<void>? holdAck;
  final ackStarted = Completer<void>();
  int ackWrites = 0, forbiddenTransactions = 0;
  void Function()? beforePreviewSet;
  void addSecond() {
    messages['m2'] = {
      'senderId': 'bob',
      'receiverId': 'alice',
      'message': 'two',
      'timestamp': 2,
    };
    preview = {
      ...preview,
      'messageId': 'm2',
      'lastMessage': 'two',
      'timestamp': 2,
      'isRead': false,
    };
  }

  @override
  DatabaseReference ref([String? path]) => ReadReference(this, path ?? '');
}

class ReadSnapshot extends Fake implements DataSnapshot {
  ReadSnapshot(this.value);
  @override
  final Object? value;
  @override
  bool get exists => value != null;
}

class ReadEvent extends Fake implements DatabaseEvent {
  ReadEvent(this.snapshot);
  @override
  final DataSnapshot snapshot;
}

class ReadReference extends Fake implements DatabaseReference {
  ReadReference(this.db, this.path);
  final ReadDatabase db;
  @override
  final String path;
  @override
  Query orderByChild(String path) => this;
  @override
  Query limitToLast(int limit) => this;
  @override
  Future<DataSnapshot> get() async => ReadSnapshot(
    jsonDecode(
      jsonEncode(path.startsWith('Chats/') ? db.messages : {'bob': db.preview}),
    ),
  );
  @override
  Future<DatabaseEvent> once([
    DatabaseEventType eventType = DatabaseEventType.value,
  ]) async => ReadEvent(await get());
  @override
  Future<void> update(Map<String, Object?> values) async {
    db.ackWrites++;
    if (!db.ackStarted.isCompleted) db.ackStarted.complete();
    if (db.holdAck != null) await db.holdAck!.future;
    for (final key in values.keys) {
      final message = db.messages[key.split('/')[2]] as Map;
      if ((message['seenBy'] as Map?)?.containsKey('alice') == true) {
        throw FirebaseException(plugin: 'database', code: 'permission-denied');
      }
    }
    for (final key in values.keys) {
      (db.messages[key.split('/')[2]] as Map)['seenBy'] = {'alice': 1};
    }
  }

  @override
  Future<void> set(Object? value) async {
    db.beforePreviewSet?.call();
    db.beforePreviewSet = null;
    final next = Map<String, dynamic>.from(value as Map);
    // Same invariant as the existing parent ACK Rules: preserve metadata and
    // require the canonical latest incoming message to have the viewer receipt.
    if (db.preview.keys.any((k) => k != 'isRead' && next[k] != db.preview[k]) ||
        (db.messages[db.preview['messageId']]['seenBy'] as Map?)?['alice'] ==
            null) {
      throw FirebaseException(plugin: 'database', code: 'permission-denied');
    }
    db.preview = next;
  }

  @override
  Future<TransactionResult> runTransaction(
    TransactionHandler updateHandler, {
    bool applyLocally = true,
  }) async {
    db.forbiddenTransactions++;
    throw FirebaseException(
      plugin: 'database',
      code: 'permission-denied',
      message: 'preview read is query-only',
    );
  }
}

ChatRepository repository(ReadDatabase db) => ChatRepository(
  firestore: MemoryFirestore({}),
  database: db,
  session: Lease(),
  currentUid: () => 'alice',
);
Future<void> mark(ChatRepository repo) => repo.markMessagesAsSeen(
  roomId: 'alice_bob',
  viewerId: 'alice',
  otherUserId: 'bob',
);

void main() {
  test(
    'read ACK uses the permitted owner query and preserves preview fields without a forbidden transaction',
    () async {
      final db = ReadDatabase();
      await mark(repository(db));
      expect(db.preview['isRead'], true);
      expect(db.preview['isPinned'], true);
      expect(db.forbiddenTransactions, 0);
    },
  );
  test(
    'overlapping read requests drain a later message without duplicate create-only ACK writes',
    () async {
      final db = ReadDatabase()..holdAck = Completer<void>();
      final repo = repository(db);
      final first = mark(repo);
      await db.ackStarted.future;
      db.addSecond();
      final second = mark(repo);
      db.holdAck!.complete();
      await Future.wait([first, second]);
      expect(db.messages['m2']['seenBy'], {'alice': 1});
      expect(db.ackWrites, 2);
      expect(db.preview['isRead'], true);
    },
  );
  test(
    'new unviewed preview arriving between query and ACK remains unread',
    () async {
      final db = ReadDatabase()..beforePreviewSet = (() {});
      db.beforePreviewSet = db.addSecond;
      await mark(repository(db));
      expect(db.preview['messageId'], 'm2');
      expect(db.preview['isRead'], false);
      expect(db.preview['isPinned'], true);
    },
  );
}
