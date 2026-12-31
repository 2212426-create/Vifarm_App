import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/firebase_providers.dart';

/// Reset cached branch Navigators only when an established identity leaves.
/// Initial Firebase restoration and token refresh retain incoming deep links.
final navigationSessionEpochProvider = StateProvider<int>((ref) {
  var uid = ref.read(authStateProvider).valueOrNull?.uid;
  ref.listen(authStateProvider, (_, next) {
    if (next.isLoading) return;
    final nextUid = next.valueOrNull?.uid;
    if (uid != null && nextUid != uid) ref.controller.state++;
    uid = nextUid;
  });
  return 0;
});
