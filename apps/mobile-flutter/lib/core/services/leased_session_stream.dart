import 'dart:async';

/// Resource lifecycle for an authorized stream. Firebase identity/lease IO stays
/// in ChatSession; this primitive owns listeners and renewal cancellation.
Stream<T> watchLeasedSession<T>(
  Stream<T> Function() source, {
  required String? Function() currentUid,
  required Stream<String?> Function() uidChanges,
  required Future<void> Function(String?) renew,
  String? peerId,
  Duration renewalInterval = const Duration(seconds: 20),
}) {
  late StreamController<T> controller;
  StreamSubscription<T>? subscription;
  StreamSubscription<String?>? authSubscription;
  Timer? timer;
  bool closed = false;
  bool refreshing = false;
  final uid = currentUid();
  Future<void> stop([Object? error, StackTrace? stack]) async {
    if (closed) return;
    closed = true;
    timer?.cancel();
    if (error != null) controller.addError(error, stack);
    await subscription?.cancel();
    await authSubscription?.cancel();
    unawaited(controller.close());
  }

  bool validSession() => uid != null && currentUid() == uid;

  Future<void> refresh() async {
    if (closed || refreshing) return;
    refreshing = true;
    try {
      if (!validSession()) {
        throw StateError('Phiên đăng nhập đã thay đổi.');
      }
      await renew(peerId);
      if (!closed && !validSession()) {
        throw StateError('Phiên đăng nhập đã thay đổi.');
      }
    } catch (e, st) {
      await stop(e, st);
      rethrow;
    } finally {
      refreshing = false;
    }
  }

  controller = StreamController<T>(
    onListen: () async {
      try {
        authSubscription = uidChanges().listen(
          (nextUid) {
            if (nextUid != uid) {
              unawaited(stop(StateError('Phiên đăng nhập đã thay đổi.')));
            }
          },
          onError: (Object error, StackTrace stack) {
            unawaited(stop(error, stack));
          },
        );
        await refresh();
        if (closed) return;
        subscription = source().listen(
          (event) {
            if (closed) return;
            if (!validSession()) {
              unawaited(stop(StateError('Phiên đăng nhập đã thay đổi.')));
              return;
            }
            controller.add(event);
          },
          onError: (Object error, StackTrace stack) {
            if (!closed) controller.addError(error, stack);
          },
          onDone: () => unawaited(stop()),
        );
        if (closed) {
          await subscription?.cancel();
          return;
        }
        timer = Timer.periodic(renewalInterval, (_) {
          unawaited(refresh().catchError((Object _) {}));
        });
      } catch (error, stack) {
        // Renewal failures may already be forwarded; stop is idempotent.
        // Source creation/listen failures must also terminate the consumer.
        await stop(error, stack);
      }
    },
    onCancel: () async {
      closed = true;
      timer?.cancel();
      await subscription?.cancel();
      await authSubscription?.cancel();
    },
  );
  return controller.stream;
}
