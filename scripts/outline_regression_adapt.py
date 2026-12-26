from pathlib import Path
for name in ['feed_pagination_test.dart','recsys_timeout_and_feed_widget_test.dart']:
 p=Path('apps/mobile-flutter/test/features/video_feed')/name;s=p.read_text(encoding='utf-8')
 s="import 'package:visibility_detector/visibility_detector.dart';\n"+s
 s=s.replace('void main() {', '''void main() {
  setUp(() { VisibilityDetectorController.instance.updateInterval = Duration.zero; });
''',1)
 if name=='feed_pagination_test.dart':s=s.replace('currentUserProvider.overrideWithValue(null),', 'currentUserProvider.overrideWithValue(null),\n          feedSessionProvider.overrideWith((ref) => Stream.value(null)),')
 if name=='recsys_timeout_and_feed_widget_test.dart':
  s=s.replace("'moderationStatus': 'approved',", "'status': 'active',\n            'moderationStatus': 'approved',")
  s=s.replace("import 'package:toptop_flutter/features/auth/providers/auth_provider.dart';\n",'')
 p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/test/video_feed_permission_test.dart');s=p.read_text(encoding='utf-8')
line="import 'package:toptop_flutter/features/video_feed/models/video_model.dart';\n";s=s.replace(line,'');s=line+s
s=s.replace('class SessionRepo implements VideoRepository {', '''class SessionRepo implements VideoRepository {
  @override
  Future<FeedPage> fetchRecommendedVideosPage({String? currentUid, DocumentSnapshot<Map<String, dynamic>>? startAfter, int pageSize = 12, Set<String> excludeIds = const {}}) async {
    calls.add(currentUid); return const FeedPage(videos: [], hasMore: false);
  }''')
p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/test/features/video_upload/wp2_wp4_wp8_upload_appeal_test.dart');s=p.read_text(encoding='utf-8')
s=s.replace('  int? _maximum;','  final int? _maximum;').replace('limit(int value) { _maximum = value; return this; }','limit(int value) => _FakeQuery(db, name, predicates, value);').replace('_FakeQuery(this.db, this.name, this.predicates);','_FakeQuery(this.db, this.name, this.predicates, [this._maximum]);')
p.write_text(s,encoding='utf-8')
