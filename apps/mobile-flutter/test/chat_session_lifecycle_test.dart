import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:toptop_flutter/core/services/application_api.dart';
import 'package:toptop_flutter/core/services/chat_session.dart';

class LeaseApi extends ApplicationApi {
  Completer<Map<String, dynamic>>? pending;
  int calls = 0;
  @override
  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    calls++;
    return pending == null ? <String, dynamic>{} : pending!.future;
  }
}

void main() {
  test(
    'concurrent peer listeners share renewal but completed grants are not cached',
    () async {
      final api = LeaseApi()..pending = Completer<Map<String, dynamic>>();
      final session = ChatSession(api: api, currentUid: () => 'alice');
      final first = session.renew('bob');
      final second = session.renew('bob');
      expect(api.calls, 1);
      api.pending!.complete({});
      await Future.wait([first, second]);
      api.pending = null;
      await session.renew('bob');
      expect(api.calls, 2);
    },
  );

  test(
    'renewal does not share requests across peers or signed-in identities',
    () async {
      String? uid = 'alice';
      final api = LeaseApi()..pending = Completer<Map<String, dynamic>>();
      final session = ChatSession(api: api, currentUid: () => uid);
      final requests = [session.renew('bob'), session.renew('charlie')];
      uid = 'dave';
      requests.add(session.renew('bob'));
      expect(api.calls, 3);
      api.pending!.complete({});
      await Future.wait(requests);
    },
  );

  test('failed renewal is not retained and next attempt can recover', () async {
    final api = LeaseApi()..pending = Completer<Map<String, dynamic>>();
    final session = ChatSession(api: api, currentUid: () => 'alice');
    final request = session.renew('bob');
    final assertion = expectLater(request, throwsStateError);
    api.pending!.completeError(StateError('denied'));
    await assertion;
    api.pending = null;
    await session.renew('bob');
    expect(api.calls, 2);
  });
  test(
    'late data after UID changes is suppressed even before auth event',
    () async {
      String? uid = 'alice';
      final auth = StreamController<String?>.broadcast();
      final source = StreamController<int>();
      final values = <int>[];
      final errors = <Object>[];
      final session = ChatSession(
        api: LeaseApi(),
        currentUid: () => uid,
        uidChanges: () => auth.stream,
      );
      final sub = session
          .watch(() => source.stream)
          .listen(values.add, onError: errors.add);
      await Future<void>.delayed(Duration.zero);
      uid = 'bob';
      source.add(99);
      await Future<void>.delayed(Duration.zero);
      expect(values, isEmpty);
      expect(errors, hasLength(1));
      expect(auth.hasListener, isFalse);
      await sub.cancel();
      await source.close();
      await auth.close();
    },
  );

  test(
    'consumer cancellation releases source and auth while renew is pending',
    () async {
      final auth = StreamController<String?>.broadcast();
      final api = LeaseApi()..pending = Completer<Map<String, dynamic>>();
      var opened = 0;
      final session = ChatSession(
        api: api,
        currentUid: () => 'alice',
        uidChanges: () => auth.stream,
      );
      final sub = session
          .watch(() {
            opened++;
            return const Stream<int>.empty();
          })
          .listen((_) {});
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();
      api.pending!.complete({});
      await Future<void>.delayed(Duration.zero);
      expect(opened, 0);
      expect(auth.hasListener, isFalse);
      await auth.close();
    },
  );

  test(
    'UID switch cancels active source immediately without a lease tick',
    () async {
      String? uid = 'alice';
      var cancellations = 0;
      final auth = StreamController<String?>.broadcast(sync: true);
      final source = StreamController<int>(
        onCancel: () {
          cancellations++;
        },
      );
      final errors = <Object>[];
      final values = <int>[];
      final done = Completer<void>();
      final session = ChatSession(
        api: LeaseApi(),
        currentUid: () => uid,
        uidChanges: () => auth.stream,
      );
      final sub = session
          .watch(() => source.stream)
          .listen(values.add, onError: errors.add, onDone: done.complete);
      await Future<void>.delayed(Duration.zero);
      source.add(1);
      await Future<void>.delayed(Duration.zero);
      uid = 'bob';
      auth.add(uid);
      source.add(2);
      await Future<void>.delayed(Duration.zero);
      expect(cancellations, 1);
      expect(values, [1]);
      expect(errors, hasLength(1));
      await done.future.timeout(const Duration(seconds: 1));
      await sub.cancel();
      await source.close();
      await auth.close();
    },
  );

  test('logout during lease renewal never opens the old source', () async {
    String? uid = 'alice';
    final auth = StreamController<String?>.broadcast(sync: true);
    final api = LeaseApi()..pending = Completer<Map<String, dynamic>>();
    var opened = 0;
    final errors = <Object>[];
    final session = ChatSession(
      api: api,
      currentUid: () => uid,
      uidChanges: () => auth.stream,
    );
    final sub = session
        .watch(() {
          opened++;
          return const Stream<int>.empty();
        })
        .listen((_) {}, onError: errors.add);
    await Future<void>.delayed(Duration.zero);
    uid = null;
    auth.add(null);
    api.pending!.complete({});
    await Future<void>.delayed(Duration.zero);
    expect(opened, 0);
    expect(errors, hasLength(1));
    await sub.cancel();
    await auth.close();
  });
}
