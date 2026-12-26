import '../../lib/features/farm_journal/models/journal_model.dart';
import '../../lib/features/farm_journal/models/journal_write_contract.dart';
import '../../lib/features/farm_journal/models/journal_video_link.dart';
import '../../lib/features/chat/models/notification_model.dart';
import '../../lib/core/constants/app_constants.dart';
import '../../lib/core/utils/commerce_money.dart';

void main() {
  var checks = 0;
  void check(bool value, String message) {
    if (!value) throw StateError(message);
    checks++;
  }

  void rejects(void Function() action, String message) {
    try {
      action();
    } on StateError {
      checks++;
      return;
    }
    throw StateError(message);
  }

  final now = DateTime(2026, 12, 26);
  JournalModel parent({int? start, String privacy = 'private'}) => JournalModel(
    id: 'season',
    ownerId: 'owner',
    name: 'Vườn cà phê',
    crop: 'Cà phê',
    farmLocation: 'Lô A',
    region: 'Lâm Đồng',
    startDate: start ?? DateTime(2026, 12, 1).millisecondsSinceEpoch,
    createdAt: 1,
    privacy: privacy,
  );
  JournalEntryModel entry({
    int? date,
    String journal = 'season',
    String? video,
    List<String> images = const [],
  }) => JournalEntryModel(
    id: 'entry',
    journalId: journal,
    recordDate: date ?? DateTime(2026, 12, 2).millisecondsSinceEpoch,
    postDate: 2,
    growthStage: 'Chăm sóc',
    title: 'Bón phân',
    notes: 'Ghi nhận công việc thực tế',
    attachedVideoUrl: video,
    attachedImageUrls: images,
  );

  check(
    JournalModel.getEarliestAllowedStartDate(DateTime(2024, 5, 31)) ==
        DateTime(2024, 2, 29),
    'Calendar months must clamp leap days',
  );
  check(
    JournalModel.getEarliestAllowedStartDate(DateTime(2026, 1, 31)) ==
        DateTime(2025, 10, 31),
    'Year boundary',
  );
  check(
    JournalModel.fromMap({}, 'legacy').startDate == 0,
    'Missing parent date must not become today',
  );
  check(
    JournalEntryModel.fromMap({}, 'legacy').recordDate == 0,
    'Missing entry date must not become today',
  );
  check(
    !JournalModel.classifyEntry(
      entry(date: 0),
      parent().startDate,
      now,
    ).isValid,
    'Undated entry must stay invalid',
  );
  check(
    !JournalModel.classifyEntry(entry(), 0, now).isValid,
    'Undated parent cannot validate children',
  );
  JournalWriteContract.validateParent(parent(), changingDate: true, now: now);
  checks++;
  JournalWriteContract.validateEntry(entry(), parent(), now: now);
  checks++;
  rejects(
    () => JournalWriteContract.validateParent(
      parent(start: DateTime(2026, 1, 1).millisecondsSinceEpoch),
      changingDate: true,
      now: now,
    ),
    'Cannot create a season outside the calendar window',
  );
  JournalWriteContract.validateParent(
    parent(start: DateTime(2026, 1, 1).millisecondsSinceEpoch),
    changingDate: false,
    now: now,
  );
  checks++;
  rejects(
    () => JournalWriteContract.validateParent(
      parent(privacy: 'unknown'),
      changingDate: false,
      now: now,
    ),
    'Invalid privacy',
  );
  rejects(
    () => JournalWriteContract.validateEntry(
      entry(date: DateTime(2026, 11, 30).millisecondsSinceEpoch),
      parent(),
      now: now,
    ),
    'Child before parent',
  );
  rejects(
    () => JournalWriteContract.validateEntry(
      entry(date: DateTime(2026, 12, 27).millisecondsSinceEpoch),
      parent(),
      now: now,
    ),
    'Future child',
  );
  rejects(
    () => JournalWriteContract.validateEntry(
      entry(journal: 'other'),
      parent(),
      now: now,
    ),
    'Wrong parent',
  );
  rejects(
    () => JournalWriteContract.validateEntry(
      entry(video: 'javascript:alert(1)'),
      parent(),
      now: now,
    ),
    'Unsafe link',
  );
  check(JournalWriteContract.revision({}) == 0, 'Legacy revision default');
  rejects(
    () => JournalWriteContract.revision({'mutationRevision': -1}),
    'Invalid revision',
  );
  final before = entry(images: ['one']).toMap();
  check(
    JournalWriteContract.matches(
      before,
      entry(images: ['one']).toMap(),
      JournalWriteContract.entryFields,
    ),
    'Equal image values must match',
  );
  check(
    !JournalWriteContract.matches(
      before,
      entry(images: ['two']).toMap(),
      JournalWriteContract.entryFields,
    ),
    'Changed images must stop a stale write',
  );
  check(
    !JournalWriteContract.matches(
      parent().toMap(),
      parent(privacy: 'public').toMap(),
      JournalWriteContract.parentFields,
    ),
    'Changed privacy must stop a stale write',
  );
  check(
    JournalModel.compareEntries(
          entry(date: 1),
          entry(date: DateTime(2026, 12, 2).millisecondsSinceEpoch),
        ) <
        0,
    'Timeline chronological order',
  );

  for (final id in ['1794633459435', 'video_A-1']) {
    check(journalVideoId(id) == id, 'Raw ID');
    check(
      journalVideoId('http://localhost:61208/#/video/$id') == id,
      'App video URL',
    );
    check(
      journalVideoId('${AppConstants.shareUrlPrefixes.first}$id') == id,
      'Existing share URL',
    );
  }
  for (final invalid in [
    'https://example.invalid/clip.mp4',
    '/store/owner',
    'javascript:alert(1)',
    '../private',
  ]) {
    check(journalVideoId(invalid) == null, 'Invalid video link: $invalid');
  }
  check(formatVnd(50000) == '50.000đ', 'VND grouping');
  check(
    formatVnd(double.nan) == 'Chưa có giá hợp lệ',
    'No false numeric fallback',
  );
  check(
    NotificationModel(
          fromUsername: 'legacy',
          action: '0',
          timestamp: 1,
        ).targetLocation ==
        null,
    'Legacy name is not an actor ID',
  );
  check(
    NotificationModel(
          fromUsername: 'actor',
          fromUid: 'owner',
          action: '0',
          timestamp: 1,
        ).targetLocation ==
        '/user/owner',
    'Follow actor target',
  );
  check(
    NotificationModel(
          fromUsername: 'actor',
          action: 'order',
          orderId: 'order',
          timestamp: 1,
        ).targetLocation ==
        '/orders/order',
    'Order target',
  );
  check(
    NotificationModel(
          fromUsername: 'actor',
          action: '0',
          orderId: 'unrelated',
          timestamp: 1,
        ).targetLocation ==
        null,
    'Wrong action must not route by an unrelated ID',
  );
  check(
    NotificationModel(
          fromUsername: 'actor',
          action: 'video_approved',
          videoId: 'video',
          timestamp: 1,
        ).targetLocation ==
        null,
    'Moderation needs version',
  );
  check(
    NotificationModel(
          fromUsername: 'actor',
          action: 'video_approved',
          videoId: 'video',
          assetVersion: 2,
          timestamp: 1,
        ).targetLocation?.contains('assetVersion=2') ==
        true,
    'Moderation exact version',
  );
  print(
    '$checks focused journal/link/notification/currency checks passed; no network or database writes.',
  );
}
