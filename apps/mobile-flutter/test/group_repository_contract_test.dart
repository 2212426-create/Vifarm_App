import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/features/chat/repositories/group_chat_repository.dart';
import 'support/memory_firestore.dart';

Map<String, Map<String, dynamic>> groupFixture() => {
  'chats/g': {
    'createdBy': 'owner',
    'memberIds': ['owner', 'reader'],
    'groupName': 'Fixture',
    'closed': false,
  },
  'chats/g/messages/seen': {
    'senderId': 'owner',
    'message': 'seen',
    'type': 'text',
    'timestamp': 1,
    'seenBy': {'reader': 123},
  },
  'chats/g/messages/new': {
    'senderId': 'owner',
    'message': 'new',
    'type': 'text',
    'timestamp': 2,
  },
};

void main() {
  test(
    'group read ACK never overwrites an existing immutable seen marker',
    () async {
      final db = MemoryFirestore(groupFixture());
      await GroupChatRepository(
        db,
        currentUid: () => 'reader',
      ).markSeen('g', 'reader', ['seen', 'new']);
      expect(db.documents['chats/g/messages/seen']!['seenBy.reader'], isNull);
      expect(
        (db.documents['chats/g/messages/seen']!['seenBy'] as Map)['reader'],
        123,
      );
      expect(
        db.documents['chats/g/messages/new']!['seenBy.reader'],
        isA<int>(),
      );
    },
  );
  test(
    'malformed legacy member IDs produce a controlled business error',
    () async {
      final db = MemoryFirestore(groupFixture());
      db.documents['chats/g']!['memberIds'] = 'legacy';
      await expectLater(
        GroupChatRepository(
          db,
          currentUid: () => 'owner',
        ).changeMembers('g', ['member'], add: true),
        throwsStateError,
      );
      expect(db.commits, 0);
    },
  );
  test('only creator manages others; a member may leave itself', () async {
    final db = MemoryFirestore(groupFixture());
    final member = GroupChatRepository(db, currentUid: () => 'reader');
    await expectLater(
      member.changeMembers('g', ['third'], add: true),
      throwsStateError,
    );
    await expectLater(
      member.changeMembers('g', ['owner'], add: false),
      throwsStateError,
    );
    expect(db.commits, 0);
    await GroupChatRepository(
      db,
      currentUid: () => 'owner',
    ).changeMembers('g', ['third', 'third'], add: true);
    expect(db.documents['chats/g']!['memberIds'], ['owner', 'reader', 'third']);
    await member.changeMembers('g', ['reader'], add: false);
    expect(db.documents['chats/g']!['memberIds'], ['owner', 'third']);
    await expectLater(
      member.send(groupId: 'g', senderId: 'reader', text: 'removed'),
      throwsStateError,
    );
    await expectLater(
      member.markSeen('g', 'reader', ['new']),
      throwsStateError,
    );
    expect(db.commits, 2);
  });
  test(
    'creator cannot remove itself and closed groups reject every mutation',
    () async {
      final db = MemoryFirestore(groupFixture());
      final repo = GroupChatRepository(db, currentUid: () => 'owner');
      await expectLater(
        repo.changeMembers('g', ['owner'], add: false),
        throwsStateError,
      );
      db.documents['chats/g']!['closed'] = true;
      await expectLater(
        repo.changeMembers('g', ['third'], add: true),
        throwsStateError,
      );
      await expectLater(
        repo.send(groupId: 'g', senderId: 'owner', text: 'closed'),
        throwsStateError,
      );
      await expectLater(repo.markSeen('g', 'owner', ['new']), throwsStateError);
      expect(db.commits, 0);
    },
  );
  test(
    'account switch during group read aborts send, membership and read ACK',
    () async {
      for (final action in ['send', 'members', 'seen']) {
        String? uid = 'owner';
        final db = MemoryFirestore(
          groupFixture(),
          beforeRead: (_) async {
            uid = 'reader';
          },
        );
        final repo = GroupChatRepository(db, currentUid: () => uid);
        final operation = switch (action) {
          'send' => repo.send(groupId: 'g', senderId: 'owner', text: 'stale'),
          'members' => repo.changeMembers('g', ['third'], add: true),
          _ => repo.markSeen('g', 'owner', ['new']),
        };
        await expectLater(operation, throwsStateError);
        expect(db.commits, 0, reason: action);
        expect(db.documents, groupFixture(), reason: action);
      }
    },
  );
  test(
    'commit rejection leaves both message and group preview unchanged',
    () async {
      final db = MemoryFirestore(groupFixture())..rejectCommit = true;
      final repo = GroupChatRepository(db, currentUid: () => 'owner');
      await expectLater(
        repo.send(groupId: 'g', senderId: 'owner', text: 'atomic'),
        throwsStateError,
      );
      expect(db.documents, groupFixture());
      db.rejectCommit = false;
      await repo.send(groupId: 'g', senderId: 'owner', text: 'atomic');
      expect(db.documents['chats/g']!['lastMessage'], 'atomic');
      expect(db.documents['chats/g/messages/generated']!['message'], 'atomic');
      expect(db.commits, 1);
    },
  );
  test(
    'ownership transfer changes only owner and old-owner replay fails stale',
    () async {
      final db = MemoryFirestore(groupFixture());
      final beforeMembers = List<String>.from(
        db.documents['chats/g']!['memberIds'] as List,
      );
      final beforeMessage = Map<String, dynamic>.from(
        db.documents['chats/g/messages/new']!,
      );
      final repo = GroupChatRepository(db, currentUid: () => 'owner');
      await repo.transferOwnership(
        'g',
        expectedOwnerId: 'owner',
        recipientId: 'reader',
        expectedMemberIds: beforeMembers,
      );
      expect(db.documents['chats/g']!['createdBy'], 'owner');
      expect(db.documents['chats/g']!['ownerId'], 'reader');
      expect(db.documents['chats/g']!['ownershipRevision'], 1);
      expect(db.documents['chats/g']!['memberIds'], beforeMembers);
      expect(db.documents['chats/g/messages/new'], beforeMessage);
      await expectLater(
        repo.transferOwnership(
          'g',
          expectedOwnerId: 'owner',
          recipientId: 'reader',
          expectedMemberIds: beforeMembers,
        ),
        throwsStateError,
      );
      expect(db.commits, 1);
    },
  );
  test(
    'ownership transfer rejects outsider, stale members, closed group and wrong actor without write',
    () async {
      for (final scenario in ['outsider', 'stale', 'closed', 'actor']) {
        final db = MemoryFirestore(groupFixture());
        if (scenario == 'closed') db.documents['chats/g']!['closed'] = true;
        final repo = GroupChatRepository(
          db,
          currentUid: () => scenario == 'actor' ? 'reader' : 'owner',
        );
        await expectLater(
          repo.transferOwnership(
            'g',
            expectedOwnerId: 'owner',
            recipientId: scenario == 'outsider' ? 'outsider' : 'reader',
            expectedMemberIds: scenario == 'stale'
                ? ['owner', 'reader', 'removed']
                : ['owner', 'reader'],
          ),
          throwsStateError,
        );
        expect(db.commits, 0);
        expect(db.documents['chats/g']!['createdBy'], 'owner');
      }
    },
  );
  test(
    'former creator has no admin rights; new owner may remove creator',
    () async {
      final db = MemoryFirestore(groupFixture());
      db.documents['chats/g']!.addAll({
        'ownerId': 'reader',
        'ownershipRevision': 1,
      });
      await expectLater(
        GroupChatRepository(
          db,
          currentUid: () => 'owner',
        ).changeMembers('g', ['third'], add: true),
        throwsStateError,
      );
      await GroupChatRepository(
        db,
        currentUid: () => 'reader',
      ).changeMembers('g', ['owner'], add: false);
      expect(db.documents['chats/g']!['memberIds'], ['reader']);
      expect(db.documents['chats/g']!['createdBy'], 'owner');
    },
  );
  test('ownership round-trip cannot replay an old owner snapshot', () async {
    final db = MemoryFirestore(groupFixture());
    db.documents['chats/g']!.addAll({
      'ownerId': 'owner',
      'ownershipRevision': 2,
    });
    await expectLater(
      GroupChatRepository(db, currentUid: () => 'owner').transferOwnership(
        'g',
        expectedOwnerId: 'owner',
        recipientId: 'reader',
        expectedMemberIds: ['owner', 'reader'],
        expectedRevision: 0,
      ),
      throwsStateError,
    );
    expect(db.commits, 0);
  });
}
