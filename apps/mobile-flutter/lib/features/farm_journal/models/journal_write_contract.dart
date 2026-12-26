import 'journal_model.dart';
import 'journal_video_link.dart';

class JournalWriteContract {
  static int revision(Map<String, dynamic> data) {
    final value = data['mutationRevision'];
    if (value == null) return 0; // Existing documents need no migration.
    if (value is! int || value < 0 || value >= 9007199254740991)
      throw StateError('Phiên bản nhật ký không hợp lệ.');
    return value;
  }

  static const parentFields = [
    'name',
    'farmLocation',
    'crop',
    'variety',
    'startDate',
    'region',
    'description',
    'status',
    'privacy',
  ];
  static const entryFields = [
    'recordDate',
    'growthStage',
    'title',
    'notes',
    'attachedVideoUrl',
    'attachedImageUrls',
    'privacy',
  ];

  static bool same(Object? a, Object? b) {
    if (a is List && b is List)
      return a.length == b.length &&
          List.generate(a.length, (i) => i).every((i) => same(a[i], b[i]));
    if (a is Map && b is Map)
      return a.length == b.length &&
          a.keys.every((k) => b.containsKey(k) && same(a[k], b[k]));
    return a == b;
  }

  static bool matches(
    Map<String, dynamic> current,
    Map<String, dynamic> expected,
    Iterable<String> fields,
  ) => fields.every((key) => same(current[key], expected[key]));

  static void validateParent(
    JournalModel journal, {
    required bool changingDate,
    DateTime? now,
  }) {
    if ([
          journal.name,
          journal.farmLocation,
          journal.crop,
          journal.region,
        ].any((s) => s.trim().isEmpty) ||
        !['public', 'private'].contains(journal.privacy) ||
        !['in_progress', 'finished'].contains(journal.status) ||
        journal.startDate <= 0) {
      throw StateError('Thông tin mùa vụ chưa hợp lệ.');
    }
    if (changingDate &&
        !JournalModel.isValidStartDate(
          DateTime.fromMillisecondsSinceEpoch(journal.startDate),
          now,
        )) {
      throw StateError('Ngày bắt đầu mùa vụ không nằm trong khoảng được phép.');
    }
  }

  static void validateEntry(
    JournalEntryModel entry,
    JournalModel parent, {
    DateTime? now,
  }) {
    if (entry.journalId != parent.id ||
        entry.recordDate <= 0 ||
        parent.startDate <= 0 ||
        [
          entry.title,
          entry.notes,
          entry.growthStage,
        ].any((s) => s.trim().isEmpty) ||
        !['public', 'private'].contains(entry.privacy)) {
      throw StateError('Thông tin ghi chép hoặc mùa vụ chưa hợp lệ.');
    }
    if (!JournalModel.isValidRecordDate(
      DateTime.fromMillisecondsSinceEpoch(entry.recordDate),
      DateTime.fromMillisecondsSinceEpoch(parent.startDate),
      now,
    )) {
      throw StateError(
        'Ngày ghi chép phải từ ngày bắt đầu mùa vụ đến hôm nay.',
      );
    }
    if ((entry.attachedVideoUrl?.trim().isNotEmpty ?? false) &&
        journalVideoId(entry.attachedVideoUrl) == null) {
      throw StateError(
        'Hãy nhập ID hoặc liên kết chia sẻ video hợp lệ trong ViFarm.',
      );
    }
  }
}
