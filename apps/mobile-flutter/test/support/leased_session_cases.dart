import 'dart:async';
import 'package:toptop_flutter/core/services/leased_session_stream.dart';

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

/// Shared cases run against the production primitive in Flutter and plain Dart.
Map<String, Future<void> Function()> leasedSessionCases() => {
  'source factory failure is forwarded and releases auth listener': () async {
    final auth = StreamController<String?>.broadcast();
    final failure = StateError('isolated source setup failure');
    final errors = <Object>[];
    final done = Completer<void>();
    final sub = watchLeasedSession<int>(
      () => throw failure,
      currentUid: () => 'test-buyer',
      uidChanges: () => auth.stream,
      renew: (_) async {},
    ).listen((_) {}, onError: errors.add, onDone: done.complete);
    try {
      await done.future.timeout(const Duration(milliseconds: 300));
      _check(
        errors.length == 1 && identical(errors.single, failure),
        'Original setup error must reach the UI once',
      );
      _check(!auth.hasListener, 'Auth listener leaked after source failure');
    } finally {
      await sub.cancel();
      await auth.close();
    }
  },
  'listen registration failure cannot leave consumer in loading': () async {
    final auth = StreamController<String?>.broadcast();
    final source = StreamController<int>();
    final occupied = source.stream.listen((_) {});
    final errors = <Object>[];
    final done = Completer<void>();
    final sub = watchLeasedSession(
      () => source.stream,
      currentUid: () => 'test-buyer',
      uidChanges: () => auth.stream,
      renew: (_) async {},
    ).listen((_) {}, onError: errors.add, onDone: done.complete);
    try {
      await done.future.timeout(const Duration(milliseconds: 300));
      _check(
        errors.length == 1 && errors.single is StateError,
        'Subscription error was swallowed',
      );
      _check(!auth.hasListener, 'Auth listener leaked after listen failure');
    } finally {
      await sub.cancel();
      await occupied.cancel();
      await source.close();
      await auth.close();
    }
  },
  'UID switch stops source and suppresses late data': () async {
    String? uid = 'test-buyer';
    final auth = StreamController<String?>.broadcast(sync: true);
    final source = StreamController<int>();
    final values = <int>[], errors = <Object>[];
    final done = Completer<void>();
    final sub = watchLeasedSession(
      () => source.stream,
      currentUid: () => uid,
      uidChanges: () => auth.stream,
      renew: (_) async {},
    ).listen(values.add, onError: errors.add, onDone: done.complete);
    try {
      await Future<void>.delayed(Duration.zero);
      source.add(1);
      await Future<void>.delayed(Duration.zero);
      uid = 'test-seller';
      auth.add(uid);
      source.add(2);
      await done.future.timeout(const Duration(milliseconds: 300));
      _check(
        values.length == 1 && values.single == 1,
        'Old-user data leaked after switch',
      );
      _check(
        errors.length == 1 && !source.hasListener && !auth.hasListener,
        'Switch did not release listeners exactly once',
      );
    } finally {
      await sub.cancel();
      await source.close();
      await auth.close();
    }
  },
  'consumer cancellation during renewal never opens a late source': () async {
    final auth = StreamController<String?>.broadcast();
    final pending = Completer<void>();
    var opened = 0;
    final sub = watchLeasedSession<int>(
      () {
        opened++;
        return const Stream.empty();
      },
      currentUid: () => 'test-buyer',
      uidChanges: () => auth.stream,
      renew: (_) => pending.future,
    ).listen((_) {});
    await Future<void>.delayed(Duration.zero);
    await sub.cancel();
    pending.complete();
    await Future<void>.delayed(Duration.zero);
    _check(
      opened == 0 && !auth.hasListener,
      'Cancelled watcher reopened or retained auth listener',
    );
    await auth.close();
  },
  'renewal denial reaches UI once and source is never opened': () async {
    final auth = StreamController<String?>.broadcast();
    final failure = StateError('isolated lease denial');
    final errors = <Object>[];
    final done = Completer<void>();
    var opened = 0;
    final sub = watchLeasedSession<int>(
      () {
        opened++;
        return const Stream.empty();
      },
      currentUid: () => 'test-buyer',
      uidChanges: () => auth.stream,
      renew: (_) async => throw failure,
    ).listen((_) {}, onError: errors.add, onDone: done.complete);
    await done.future.timeout(const Duration(milliseconds: 300));
    _check(
      opened == 0 &&
          errors.length == 1 &&
          identical(errors.single, failure) &&
          !auth.hasListener,
      'Lease failure was duplicated or source opened',
    );
    await sub.cancel();
    await auth.close();
  },
  'consumer cancellation stops renewal timer and listeners': () async {
    final auth = StreamController<String?>.broadcast();
    final source = StreamController<int>();
    final renewed = Completer<void>();
    var calls = 0;
    final sub = watchLeasedSession(
      () => source.stream,
      currentUid: () => 'test-buyer',
      uidChanges: () => auth.stream,
      renewalInterval: const Duration(milliseconds: 5),
      renew: (_) async {
        calls++;
        if (calls >= 2 && !renewed.isCompleted) renewed.complete();
      },
    ).listen((_) {});
    await renewed.future.timeout(const Duration(seconds: 1));
    await sub.cancel();
    final afterCancel = calls;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    _check(
      calls == afterCancel && !auth.hasListener && !source.hasListener,
      'Renewal or listeners survived consumer cancellation',
    );
    await source.close();
    await auth.close();
  },
};
