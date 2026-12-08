# VF-21 code references

Working tree hiện tại; không phải Rules đang deploy.

## lib/features/video_feed/repositories/video_repository.dart

- [lib/features/video_feed/repositories/video_repository.dart:30](../../lib/features/video_feed/repositories/video_repository.dart#L30) — `Future<List<VideoModel>> getRecommendedVideos(String? currentUid) async {`
- [lib/features/video_feed/repositories/video_repository.dart:34](../../lib/features/video_feed/repositories/video_repository.dart#L34) — `? _optional(`
- [lib/features/video_feed/repositories/video_repository.dart:48](../../lib/features/video_feed/repositories/video_repository.dart#L48) — `final verified = await _verifyRecommendations(aiVideos, currentUid);`
- [lib/features/video_feed/repositories/video_repository.dart:53](../../lib/features/video_feed/repositories/video_repository.dart#L53) — `? _optional(`
- [lib/features/video_feed/repositories/video_repository.dart:59](../../lib/features/video_feed/repositories/video_repository.dart#L59) — `final allVideos = await _publicVideos(currentUid);`
- [lib/features/video_feed/repositories/video_repository.dart:98](../../lib/features/video_feed/repositories/video_repository.dart#L98) — `Future<List<VideoModel>> getLamDongVideos(String? currentUid) async {`
- [lib/features/video_feed/repositories/video_repository.dart:99](../../lib/features/video_feed/repositories/video_repository.dart#L99) — `final allVideos = await _publicVideos(currentUid);`
- [lib/features/video_feed/repositories/video_repository.dart:112](../../lib/features/video_feed/repositories/video_repository.dart#L112) — `final topInterests = await _optional(`
- [lib/features/video_feed/repositories/video_repository.dart:318](../../lib/features/video_feed/repositories/video_repository.dart#L318) — `Future<List<VideoModel>> getFollowingVideos(String currentUid) async {`
- [lib/features/video_feed/repositories/video_repository.dart:340](../../lib/features/video_feed/repositories/video_repository.dart#L340) — `await _publicVideos(`
- [lib/features/video_feed/repositories/video_repository.dart:370](../../lib/features/video_feed/repositories/video_repository.dart#L370) — `_diagnostic(operation, uid, 'code=${error.code}');`
- [lib/features/video_feed/repositories/video_repository.dart:375](../../lib/features/video_feed/repositories/video_repository.dart#L375) — `Future<List<String>> _optional(`
- [lib/features/video_feed/repositories/video_repository.dart:395](../../lib/features/video_feed/repositories/video_repository.dart#L395) — `Future<List<VideoModel>> _publicVideos(`
- [lib/features/video_feed/repositories/video_repository.dart:405](../../lib/features/video_feed/repositories/video_repository.dart#L405) — `() => publicVideoFeedQuery(`
- [lib/features/video_feed/repositories/video_repository.dart:419](../../lib/features/video_feed/repositories/video_repository.dart#L419) — `() => publicVideoFeedQuery(`
- [lib/features/video_feed/repositories/video_repository.dart:443](../../lib/features/video_feed/repositories/video_repository.dart#L443) — `Future<List<VideoModel>> _verifyRecommendations(`

## lib/features/video_feed/repositories/video_feed_query.dart

- [lib/features/video_feed/repositories/video_feed_query.dart:6](../../lib/features/video_feed/repositories/video_feed_query.dart#L6) — `Query<Map<String, dynamic>> publicVideoFeedQuery(`

## lib/features/video_feed/providers/video_provider.dart

- [lib/features/video_feed/providers/video_provider.dart:30](../../lib/features/video_feed/providers/video_provider.dart#L30) — `final feedSessionProvider = StreamProvider<User?>((ref) {`
- [lib/features/video_feed/providers/video_provider.dart:35](../../lib/features/video_feed/providers/video_provider.dart#L35) — `final user = await ref.watch(feedSessionProvider.future);`
- [lib/features/video_feed/providers/video_provider.dart:36](../../lib/features/video_feed/providers/video_provider.dart#L36) — `return ref.watch(videoRepositoryProvider).getRecommendedVideos(user?.uid);`
- [lib/features/video_feed/providers/video_provider.dart:41](../../lib/features/video_feed/providers/video_provider.dart#L41) — `final user = await ref.watch(feedSessionProvider.future);`
- [lib/features/video_feed/providers/video_provider.dart:42](../../lib/features/video_feed/providers/video_provider.dart#L42) — `return ref.watch(videoRepositoryProvider).getLamDongVideos(user?.uid);`
- [lib/features/video_feed/providers/video_provider.dart:49](../../lib/features/video_feed/providers/video_provider.dart#L49) — `final user = await ref.watch(feedSessionProvider.future);`
- [lib/features/video_feed/providers/video_provider.dart:51](../../lib/features/video_feed/providers/video_provider.dart#L51) — `return ref.watch(videoRepositoryProvider).getFollowingVideos(user.uid);`

## lib/features/video_feed/layouts/video_feed_screen.dart

- [lib/features/video_feed/layouts/video_feed_screen.dart:139](../../lib/features/video_feed/layouts/video_feed_screen.dart#L139) — `'Không thể tải video. Vui lòng thử lại.',`
- [lib/features/video_feed/layouts/video_feed_screen.dart:160](../../lib/features/video_feed/layouts/video_feed_screen.dart#L160) — `'Thử lại',`

## lib/features/video_feed/widgets/video_player_widget.dart

- [lib/features/video_feed/widgets/video_player_widget.dart:191](../../lib/features/video_feed/widgets/video_player_widget.dart#L191) — `_observeTelemetry(`
- [lib/features/video_feed/widgets/video_player_widget.dart:208](../../lib/features/video_feed/widgets/video_player_widget.dart#L208) — `_observeTelemetry(repo.recordCampaignView(widget.video.videoId));`
- [lib/features/video_feed/widgets/video_player_widget.dart:212](../../lib/features/video_feed/widgets/video_player_widget.dart#L212) — `void _observeTelemetry(Future<void> operation) {`
- [lib/features/video_feed/widgets/video_player_widget.dart:215](../../lib/features/video_feed/widgets/video_player_widget.dart#L215) — `'[VF21] telemetry-write code=${error is FirebaseException ? error.code : error.runtimeType}',`
- [lib/features/video_feed/widgets/video_player_widget.dart:232](../../lib/features/video_feed/widgets/video_player_widget.dart#L232) — `_observeTelemetry(`
- [lib/features/video_feed/widgets/video_player_widget.dart:243](../../lib/features/video_feed/widgets/video_player_widget.dart#L243) — `_observeTelemetry(`
- [lib/features/video_feed/widgets/video_player_widget.dart:259](../../lib/features/video_feed/widgets/video_player_widget.dart#L259) — `_observeTelemetry(`
- [lib/features/video_feed/widgets/video_player_widget.dart:383](../../lib/features/video_feed/widgets/video_player_widget.dart#L383) — `'Không phát được video. Thử lại',`

## test/video_feed_permission_test.dart

- [test/video_feed_permission_test.dart:234](../../test/video_feed_permission_test.dart#L234) — `Future<List<VideoModel>> getRecommendedVideos(String? uid) async {`
- [test/video_feed_permission_test.dart:240](../../test/video_feed_permission_test.dart#L240) — `Future<List<VideoModel>> getFollowingVideos(String uid) async {`
- [test/video_feed_permission_test.dart:279](../../test/video_feed_permission_test.dart#L279) — `find.text('Không thể tải video. Vui lòng thử lại.'),`
- [test/video_feed_permission_test.dart:283](../../test/video_feed_permission_test.dart#L283) — `await tester.tap(find.text('Thử lại'));`
- [test/video_feed_permission_test.dart:295](../../test/video_feed_permission_test.dart#L295) — `test('Follow uses canonical author IDs and all public constraints', () async {`
- [test/video_feed_permission_test.dart:302](../../test/video_feed_permission_test.dart#L302) — `final result = await OptionalDeniedRepo(db).getFollowingVideos('viewer');`
- [test/video_feed_permission_test.dart:307](../../test/video_feed_permission_test.dart#L307) — `test(`
- [test/video_feed_permission_test.dart:317](../../test/video_feed_permission_test.dart#L317) — `publicVideoFeedQuery(db, ordered: ordered, authorIds: authors)`
- [test/video_feed_permission_test.dart:327](../../test/video_feed_permission_test.dart#L327) — `() => publicVideoFeedQuery(db, authorIds: []),`
- [test/video_feed_permission_test.dart:332](../../test/video_feed_permission_test.dart#L332) — `test(`
- [test/video_feed_permission_test.dart:338](../../test/video_feed_permission_test.dart#L338) — `(await repo.getRecommendedVideos('viewer')).single.videoId,`
- [test/video_feed_permission_test.dart:341](../../test/video_feed_permission_test.dart#L341) — `expect((await repo.getLamDongVideos('viewer')).single.videoId, 'public');`
- [test/video_feed_permission_test.dart:344](../../test/video_feed_permission_test.dart#L344) — `test('Only missing index triggers constrained bounded fallback', () async {`
- [test/video_feed_permission_test.dart:349](../../test/video_feed_permission_test.dart#L349) — `await OptionalDeniedRepo(db).getRecommendedVideos(null),`
- [test/video_feed_permission_test.dart:356](../../test/video_feed_permission_test.dart#L356) — `test(`
- [test/video_feed_permission_test.dart:361](../../test/video_feed_permission_test.dart#L361) — `OptionalDeniedRepo(db).getRecommendedVideos(null),`
- [test/video_feed_permission_test.dart:373](../../test/video_feed_permission_test.dart#L373) — `test(`
- [test/video_feed_permission_test.dart:387](../../test/video_feed_permission_test.dart#L387) — `).getRecommendedVideos(null)).map((v) => v.videoId),`
- [test/video_feed_permission_test.dart:392](../../test/video_feed_permission_test.dart#L392) — `test(`
- [test/video_feed_permission_test.dart:397](../../test/video_feed_permission_test.dart#L397) — `OptionalDeniedRepo(db).getFollowingVideos('viewer'),`
- [test/video_feed_permission_test.dart:402](../../test/video_feed_permission_test.dart#L402) — `test('Empty follows return empty without querying videos', () async {`
- [test/video_feed_permission_test.dart:404](../../test/video_feed_permission_test.dart#L404) — `expect(await OptionalDeniedRepo(db).getFollowingVideos('viewer'), isEmpty);`
- [test/video_feed_permission_test.dart:407](../../test/video_feed_permission_test.dart#L407) — `test(`
- [test/video_feed_permission_test.dart:427](../../test/video_feed_permission_test.dart#L427) — `).getRecommendedVideos(null);`
- [test/video_feed_permission_test.dart:432](../../test/video_feed_permission_test.dart#L432) — `test('Lam Dong empty is data, not a permission error', () async {`
- [test/video_feed_permission_test.dart:434](../../test/video_feed_permission_test.dart#L434) — `expect(await OptionalDeniedRepo(db).getLamDongVideos(null), isEmpty);`
- [test/video_feed_permission_test.dart:436](../../test/video_feed_permission_test.dart#L436) — `test(`
- [test/video_feed_permission_test.dart:443](../../test/video_feed_permission_test.dart#L443) — `feedSessionProvider.overrideWith((ref) => session.stream),`

## test/firestore/feed_contract.rules

- [test/firestore/feed_contract.rules:15](../../test/firestore/feed_contract.rules#L15) — `allow get: if publicVideo() || owner(resource.data.authorId) || staff();`
- [test/firestore/feed_contract.rules:16](../../test/firestore/feed_contract.rules#L16) — `allow list: if request.query.limit != null && request.query.limit <= 50`
- [test/firestore/feed_contract.rules:22](../../test/firestore/feed_contract.rules#L22) — `allow read: if owner(uid);`
- [test/firestore/feed_contract.rules:25](../../test/firestore/feed_contract.rules#L25) — `allow read: if owner(uid);`
- [test/firestore/feed_contract.rules:28](../../test/firestore/feed_contract.rules#L28) — `allow read: if owner(uid);`

## test/firestore/feed_rules_test.cjs


