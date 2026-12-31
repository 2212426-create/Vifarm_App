import 'package:toptop_flutter/core/services/cloudinary_media_service.dart'
    show CloudinaryMediaService;
// ignore_for_file: subtype_of_sealed_class
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart' show FirebaseDatabase;
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import '../../helpers/evidence_capture.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:toptop_flutter/core/constants/app_constants.dart';
import 'package:toptop_flutter/features/profile/repositories/profile_repository.dart';
import 'package:toptop_flutter/features/video_upload/layouts/video_copyright_detail_sheet.dart';
import 'package:toptop_flutter/features/video_upload/providers/upload_provider.dart';
import 'package:toptop_flutter/features/video_upload/repositories/upload_repository.dart';
import 'package:toptop_flutter/features/video_upload/services/copyright_coordinator_service.dart';
import 'package:toptop_flutter/features/video_upload/services/firebase_copyright_service.dart';
import '../../support/memory_firestore.dart';

/// XFile giả lập phát nhiều chunk qua `openRead()`, và NÉM LỖI nếu có ai gọi `readAsBytes()`.
class _StrictStreamingXFile extends XFile {
  final List<Uint8List> _chunks;

  _StrictStreamingXFile(this._chunks, {String name = 'stream_test.mp4'})
    : super('', name: name);

  @override
  Future<int> length() async {
    var sum = 0;
    for (final c in _chunks) {
      sum += c.length;
    }
    return sum;
  }

  @override
  Stream<Uint8List> openRead([int? start, int? end]) {
    return Stream<Uint8List>.fromIterable(_chunks);
  }

  @override
  Future<Uint8List> readAsBytes() {
    throw StateError('WP8 violation: readAsBytes() must NOT be called!');
  }
}

/// Client HTTP đọc ByteStream theo từng chunk mà không gom toàn bộ body trước.
class _ChunkObservingHttpClient extends http.BaseClient {
  final String responseBody;
  int receivedBytes = 0;

  _ChunkObservingHttpClient({required this.responseBody});

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final stream = request.finalize();
    await for (final chunk in stream) {
      receivedBytes += chunk.length;
    }
    return http.StreamedResponse(
      Stream<List<int>>.value(utf8.encode(responseBody)),
      200,
      headers: const {'content-type': 'application/json'},
    );
  }
}

class _InMemoryFirestore implements FirebaseFirestore {
  final Map<String, Map<String, Map<String, dynamic>>> store = {};
  final StreamController<String> _changes =
      StreamController<String>.broadcast();

  Map<String, Map<String, dynamic>> _col(String name) =>
      store.putIfAbsent(name, () => {});

  void _notify(String colName) {
    if (!_changes.isClosed) {
      _changes.add(colName);
    }
  }

  @override
  CollectionReference<Map<String, dynamic>> collection(String collectionPath) {
    return _FakeCollectionRef(this, collectionPath);
  }

  @override
  WriteBatch batch() => _FakeWriteBatch(this);

  @override
  Future<T> runTransaction<T>(
    TransactionHandler<T> transactionHandler, {
    Duration timeout = const Duration(seconds: 30),
    int maxAttempts = 5,
  }) async {
    final tx = _FakeTransaction(this);
    return await transactionHandler(tx);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeCollectionRef implements CollectionReference<Map<String, dynamic>> {
  final _InMemoryFirestore db;
  final String name;
  _FakeCollectionRef(this.db, this.name);

  @override
  DocumentReference<Map<String, dynamic>> doc([String? path]) {
    final id = path ?? 'doc_${DateTime.now().microsecondsSinceEpoch}';
    return _FakeDocRef(db, name, id);
  }

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) {
    return _FakeQuery(db, name, [
      if (field is String && isEqualTo != null)
        (Map<String, dynamic> d) => d[field] == isEqualTo,
    ]);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeQuery implements Query<Map<String, dynamic>> {
  final int? _maximum;
  @override
  Query<Map<String, dynamic>> limit(int value) =>
      _FakeQuery(db, name, predicates, value);
  final _InMemoryFirestore db;
  final String name;
  final List<bool Function(Map<String, dynamic>)> predicates;

  _FakeQuery(this.db, this.name, this.predicates, [this._maximum]);

  @override
  Query<Map<String, dynamic>> where(
    Object field, {
    Object? isEqualTo,
    Object? isNotEqualTo,
    Object? isLessThan,
    Object? isLessThanOrEqualTo,
    Object? isGreaterThan,
    Object? isGreaterThanOrEqualTo,
    Object? arrayContains,
    Iterable<Object?>? arrayContainsAny,
    Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn,
    bool? isNull,
  }) {
    return _FakeQuery(db, name, [
      ...predicates,
      if (field is String && isEqualTo != null)
        (Map<String, dynamic> d) => d[field] == isEqualTo,
    ]);
  }

  @override
  Stream<QuerySnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) async* {
    QuerySnapshot<Map<String, dynamic>> buildSnap() {
      final col = db._col(name);
      final matched = col.entries
          .where((e) => predicates.every((p) => p(e.value)))
          .map(
            (e) => _FakeQueryDocSnap(e.key, Map<String, dynamic>.from(e.value)),
          )
          .toList();
      return _FakeQuerySnapshot(
        matched.take(_maximum ?? matched.length).toList(),
      );
    }

    yield buildSnap();
    await for (final changedCol in db._changes.stream) {
      if (changedCol == name) {
        yield buildSnap();
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeQuerySnapshot implements QuerySnapshot<Map<String, dynamic>> {
  @override
  final List<QueryDocumentSnapshot<Map<String, dynamic>>> docs;

  _FakeQuerySnapshot(this.docs);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeQueryDocSnap implements QueryDocumentSnapshot<Map<String, dynamic>> {
  @override
  final String id;
  final Map<String, dynamic> _data;

  _FakeQueryDocSnap(this.id, this._data);

  @override
  Map<String, dynamic> data() => _data;

  @override
  bool get exists => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDocRef implements DocumentReference<Map<String, dynamic>> {
  final _InMemoryFirestore db;
  final String colName;
  @override
  final String id;

  _FakeDocRef(this.db, this.colName, this.id);

  @override
  Future<void> set(Map<String, dynamic> data, [SetOptions? options]) async {
    db._col(colName)[id] = Map<String, dynamic>.from(data);
    db._notify(colName);
  }

  @override
  Future<void> update(Map<Object, Object?> data) async {
    final cur = db._col(colName)[id] ?? <String, dynamic>{};
    for (final entry in data.entries) {
      if (entry.value == FieldValue.delete()) {
        cur.remove(entry.key.toString());
      } else {
        cur[entry.key.toString()] = entry.value;
      }
    }
    db._col(colName)[id] = cur;
    db._notify(colName);
  }

  @override
  Future<DocumentSnapshot<Map<String, dynamic>>> get([
    GetOptions? options,
  ]) async {
    final raw = db._col(colName)[id];
    return _FakeDocSnap(
      id,
      raw == null ? null : Map<String, dynamic>.from(raw),
    );
  }

  @override
  Stream<DocumentSnapshot<Map<String, dynamic>>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) async* {
    DocumentSnapshot<Map<String, dynamic>> buildSnap() {
      final raw = db._col(colName)[id];
      return _FakeDocSnap(
        id,
        raw == null ? null : Map<String, dynamic>.from(raw),
      );
    }

    yield buildSnap();
    await for (final changedCol in db._changes.stream) {
      if (changedCol == colName) {
        yield buildSnap();
      }
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeDocSnap implements DocumentSnapshot<Map<String, dynamic>> {
  @override
  final String id;
  final Map<String, dynamic>? _data;

  _FakeDocSnap(this.id, this._data);

  @override
  bool get exists => _data != null;

  @override
  Map<String, dynamic>? data() => _data;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWriteBatch implements WriteBatch {
  final _InMemoryFirestore db;
  final List<void Function()> _ops = [];

  _FakeWriteBatch(this.db);

  @override
  void set<T>(DocumentReference<T> document, T data, [SetOptions? options]) {
    final ref = document as _FakeDocRef;
    final map = Map<String, dynamic>.from(data as Map);
    _ops.add(() {
      db._col(ref.colName)[ref.id] = map;
      db._notify(ref.colName);
    });
  }

  @override
  void update<T>(DocumentReference<T> document, T data) {
    final ref = document as _FakeDocRef;
    final map = data as Map<Object, Object?>;
    _ops.add(() {
      final cur = db._col(ref.colName)[ref.id] ?? <String, dynamic>{};
      for (final entry in map.entries) {
        cur[entry.key.toString()] = entry.value;
      }
      db._col(ref.colName)[ref.id] = cur;
      db._notify(ref.colName);
    });
  }

  @override
  Future<void> commit() async {
    for (final op in _ops) {
      op();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeTransaction implements Transaction {
  final _InMemoryFirestore db;
  _FakeTransaction(this.db);

  @override
  Future<DocumentSnapshot<T>> get<T>(
    DocumentReference<T> documentReference,
  ) async {
    final ref = documentReference as _FakeDocRef;
    final raw = db._col(ref.colName)[ref.id];
    return _FakeDocSnap(
          ref.id,
          raw == null ? null : Map<String, dynamic>.from(raw),
        )
        as DocumentSnapshot<T>;
  }

  @override
  Transaction update(
    DocumentReference<Object?> documentReference,
    Map<Object, Object?> data,
  ) {
    final ref = documentReference as _FakeDocRef;
    final cur = db._col(ref.colName)[ref.id] ?? <String, dynamic>{};
    for (final entry in data.entries) {
      if (entry.value == FieldValue.delete()) {
        cur.remove(entry.key.toString());
      } else {
        cur[entry.key.toString()] = entry.value;
      }
    }
    db._col(ref.colName)[ref.id] = cur;
    db._notify(ref.colName);
    return this;
  }

  @override
  Transaction set<T>(
    DocumentReference<T> documentReference,
    T data, [
    SetOptions? options,
  ]) {
    final ref = documentReference as _FakeDocRef;
    db._col(ref.colName)[ref.id] = Map<String, dynamic>.from(data as Map);
    db._notify(ref.colName);
    return this;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStorage implements FirebaseStorage {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRealtimeDb implements FirebaseDatabase {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test('legacy moderation approval never fabricates analysis readiness or playback proof', () {
    final status = FirebaseCopyrightService.mapVideoDoc('legacy', {
      'authorId': 'creator', 'moderationStatus': 'approved',
      'videoUri': 'https://example.invalid/metadata-only-no-fetch.mp4',
    });
    expect(status.analysisStatus, 'unknown');
    expect(status.mediaState, 'unknown');
    expect(status.isPublic, isFalse);
    expect(status.jobStatus, isNull);
    expect(status.publicPlaybackUrl, isNull);
    final inconsistent = FirebaseCopyrightService.mapVideoDoc('legacy-public', {
      'authorId': 'creator', 'moderationStatus': 'approved', 'isPublic': true,
      'mediaState': 'pending_analysis', 'analysisStatus': 'queued',
    });
    expect(inconsistent.hasUnconfirmedPublicState, isTrue);
    expect(inconsistent.displayStatusLabel, contains('Chưa xác nhận'));
    expect(inconsistent.publicPlaybackUrl, isNull);
  });
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('WP2 Simplified Upload States & Draft Persistence', () {
    test(
      'maps strictly to the 6 user-facing states without technical jargon',
      () {
        const preparing = UploadState(status: UploadStatus.preparing);
        expect(preparing.simpleUserStatusLabel, 'Đang chuẩn bị video');

        const uploading = UploadState(
          status: UploadStatus.uploading,
          progress: 0.42,
          bytesSent: 420,
          totalBytes: 1000,
        );
        expect(uploading.simpleUserStatusLabel, 'Đang tải lên — 42%');

        const queued = UploadState(status: UploadStatus.queued);
        expect(queued.simpleUserStatusLabel, 'Đã tải lên, đang xử lý');

        const analyzing = UploadState(status: UploadStatus.analyzing);
        expect(analyzing.simpleUserStatusLabel, 'Đã tải lên, đang xử lý');

        const approved = UploadState(status: UploadStatus.approved);
        expect(approved.simpleUserStatusLabel, 'Đã đăng');

        const restricted = UploadState(
          status: UploadStatus.copyrightRestricted,
        );
        expect(restricted.simpleUserStatusLabel, 'Video bị hạn chế công khai');

        const rejected = UploadState(status: UploadStatus.rejected);
        expect(rejected.simpleUserStatusLabel, 'Video bị hạn chế công khai');

        const failed = UploadState(status: UploadStatus.error);
        expect(failed.simpleUserStatusLabel, 'Tải lên thất bại — Thử lại');
      },
    );

    test(
      'FirebaseCopyrightService.mapVideoDoc hides SHA-256/pHash/DINOv2 and similarity scores',
      () {
        final status = FirebaseCopyrightService.mapVideoDoc('vid_x', {
          'videoId': 'vid_x',
          'authorId': 'creator_1',
          'title': 'Kỹ thuật tưới tiêu',
          'moderationStatus': 'pending_review',
          'analysisStatus': 'completed',
          'isPublic': false,
          'analysisSummary': {
            'conclusion': 'similarity_candidates_found',
            'candidateCount': 2,
            'topMatchVideoId': 'secret_source_123',
            'highestMethod': 'dinov2',
            'highestScore': 0.9123,
          },
        });

        expect(status.creatorStatusLabel, 'Chờ kiểm duyệt');
        expect(status.creatorExplanation, isNot(contains('SHA-256')));
        expect(status.creatorExplanation, isNot(contains('pHash')));
        expect(status.creatorExplanation, isNot(contains('DINOv2')));
        expect(status.creatorExplanation, isNot(contains('dinov2')));
        expect(status.creatorExplanation, isNot(contains('secret_source_123')));
        expect(status.creatorExplanation, isNot(contains('91.2%')));
        expect(status.reviewNote ?? '', isNot(contains('dinov2')));
        expect(status.reviewNote ?? '', isNot(contains('secret_source_123')));
      },
    );

    test(
      'UploadDraftPersistence saves, restores, and clears draft + recovery metadata',
      () async {
        const draft = UploadDraft(
          description: 'Trồng sầu riêng mùa nắng #saurieng #lamdong',
          topic: 'farming_experience',
          isCopyrightProtected: true,
          isSponsored: false,
          allowDownload: false,
          isDalatCampaign: true,
          crop: 'Sầu riêng',
          updatedAtMs: 1700000000000,
        );

        await UploadDraftPersistence.saveDraft(draft, ownerUid: 'creator_a');
        final restored = await UploadDraftPersistence.loadDraft(
          ownerUid: 'creator_a',
        );
        expect(restored, isNotNull);
        expect(restored!.description, draft.description);
        expect(restored.topic, 'farming_experience');
        expect(restored.isCopyrightProtected, isTrue);
        expect(restored.allowDownload, isFalse);
        expect(restored.isDalatCampaign, isTrue);
        expect(restored.crop, 'Sầu riêng');

        await UploadDraftPersistence.savePendingRecovery(
          const PendingUploadRecovery(
            videoId: 'vid_interrupted_1',
            filePath: '/tmp/v.mp4',
            description: 'Draft',
            isCopyrightProtected: true,
            updatedAtMs: 1700000001000,
          ),
          ownerUid: 'creator_a',
        );
        final rec = await UploadDraftPersistence.loadPendingRecovery(
          ownerUid: 'creator_a',
        );
        expect(rec, isNotNull);
        expect(rec!.videoId, 'vid_interrupted_1');

        await UploadDraftPersistence.clearDraft(ownerUid: 'creator_a');
        await UploadDraftPersistence.clearPendingRecovery(
          ownerUid: 'creator_a',
        );
        expect(
          await UploadDraftPersistence.loadDraft(ownerUid: 'creator_a'),
          isNull,
        );
        expect(
          await UploadDraftPersistence.loadPendingRecovery(
            ownerUid: 'creator_a',
          ),
          isNull,
        );
      },
    );

    test(
      'waitForAnalysis=false returns immediately after analysis_requests is written',
      () async {
        final db = MemoryFirestore({});
        final client = _ChunkObservingHttpClient(
          responseBody: jsonEncode({
            'secure_url':
                'https://res.cloudinary.com/dbxinpidm/video/upload/v1700/test.mp4',
          }),
        );
        final repo = UploadRepository(
          firestore: db,
          cloudinaryService: CloudinaryMediaService(
            cloudName: 'test-cloud',
            uploadPreset: 'test-preset',
            client: client,
          ),
        );
        final fbService = FirebaseCopyrightService(
          firestore: db,
          storage: _FakeStorage(),
          uploadRepository: repo,
          currentUid: () => 'uid_creator_a',
        );
        final notifier = UploadNotifier(
          repo,
          firebaseCopyright: fbService,
          isLocalDemoMode: false,
          maxPollDuration: const Duration(seconds: 30),
        );

        final file = _StrictStreamingXFile([
          Uint8List.fromList(List<int>.filled(1024, 1)),
          Uint8List.fromList(List<int>.filled(1024, 2)),
        ]);

        final ok = await notifier.uploadAndSaveVideo(
          file: file,
          description: 'Video quay trực tiếp',
          authorId: 'uid_creator_a',
          username: 'creator_a',
          hashtags: const ['nongnghiep'],
          idempotentVideoId: 'vid_immediate_1',
          waitForAnalysis: false,
        );

        expect(ok, isTrue);
        expect(notifier.state.simpleUserStatusLabel, 'Đã tải lên, đang xử lý');
        expect(
          db.documents['analysis_requests/vid_immediate_1_v1']?['status'],
          'requested',
        );
        expect(
          db.documents['videos/vid_immediate_1']?['sourceVideoUri'],
          'https://res.cloudinary.com/dbxinpidm/video/upload/v1700/test.mp4',
        );
        expect(
          db.documents['videos/vid_immediate_1']?['playbackUrl'],
          isNull, // Worker-owned projection is forbidden in client upload payload.
        );
      },
    );
  });

  group('WP8 Upload Streaming, Byte Progress & Pre-Compression Flag', () {
    test('client pre-compression flag is evaluated and OFF by default', () {
      expect(AppConstants.enableClientPreCompression, isFalse);
    });

    test(
      'streams chunks without calling readAsBytes() and emits real fractional progress',
      () async {
        final db = _InMemoryFirestore();
        final client = _ChunkObservingHttpClient(
          responseBody: jsonEncode({
            'secure_url':
                'https://res.cloudinary.com/dbxinpidm/video/upload/v1700/sample.mp4',
          }),
        );
        final repo = UploadRepository(
          firestore: db,
          cloudinaryService: CloudinaryMediaService(
            cloudName: 'test-cloud',
            uploadPreset: 'test-preset',
            client: client,
          ),
        );

        // 4 chunks x 4096 bytes = 16384 bytes; readAsBytes() throws StateError if ever called
        final streamingFile = _StrictStreamingXFile([
          Uint8List.fromList(List<int>.filled(4096, 10)),
          Uint8List.fromList(List<int>.filled(4096, 20)),
          Uint8List.fromList(List<int>.filled(4096, 30)),
          Uint8List.fromList(List<int>.filled(4096, 40)),
        ]);

        final reportedFractions = <double>[];
        final reportedBytes = <(int, int)>[];

        final secureUrl = await repo.uploadVideoToCloudinaryWithBytes(
          file: streamingFile,
          onProgress: reportedFractions.add,
          onBytesProgress: (sent, total) => reportedBytes.add((sent, total)),
        );

        expect(
          secureUrl,
          'https://res.cloudinary.com/dbxinpidm/video/upload/v1700/sample.mp4',
        );
        expect(client.receivedBytes, greaterThan(16384));
        expect(reportedFractions.any((p) => p > 0.0 && p < 1.0), isTrue);
        expect(reportedFractions.last, equals(1.0));
        expect(reportedBytes.last.$1, equals(reportedBytes.last.$2));
      },
    );

    test(
      'CloudinaryMediaUrlBuilder derives non-destructive playback & thumbnail URLs',
      () {
        const raw =
            'https://res.cloudinary.com/dbxinpidm/video/upload/v171234/abc/clip.mov';
        expect(
          CloudinaryMediaUrlBuilder.buildPlaybackUrl(raw),
          'https://res.cloudinary.com/dbxinpidm/video/upload/f_mp4,vc_h264,q_auto:good,br_1500k,h_720,c_limit/v171234/abc/clip.mp4',
        );
        expect(
          CloudinaryMediaUrlBuilder.buildThumbnailUrl(raw),
          'https://res.cloudinary.com/dbxinpidm/video/upload/so_0,f_jpg,q_auto:good,w_480,c_limit/v171234/abc/clip.jpg',
        );
        const nonCloudinary = 'https://assets.mixkit.co/videos/sample.mp4';
        expect(
          CloudinaryMediaUrlBuilder.buildPlaybackUrl(nonCloudinary),
          nonCloudinary,
        );
      },
    );
  });

  group('WP4 Creator Video Profile, Appeals & Replacement', () {
    test(
      'a replacement awaiting review does not show the old decision time',
      () {
        final status = CoordinatorVideoStatus.fromJson({
          'moderationStatus': 'pending_review',
          'reviewedAt': 100,
          'restrictedAtMs': 120,
          'updatedAt': 200,
        });
        expect(status.effectiveDecisionTimestampMs, 200);
      },
    );

    test(
      'a replacement does not inherit the previous asset protection denial',
      () {
        final status = FirebaseCopyrightService.mapVideoDoc('replacement', {
          'assetVersion': 2,
          'replacedFromVersion': 1,
          'moderationStatus': 'pending_review',
          'copyrightProtectionRequested': true,
          'copyrightProtectionStatus': 'denied',
        });
        expect(status.copyrightProtectionStatus, 'pending_approval');
      },
    );

    test('creatorStatusLabel maps all creator statuses cleanly', () {
      CoordinatorVideoStatus makeStatus({
        String moderationStatus = 'pending_review',
        bool isPublic = false,
        String analysisStatus = 'queued',
        String jobStatus = 'queued',
        String appealStatus = 'none',
      }) {
        return CoordinatorVideoStatus(
          videoId: 'v1',
          authorId: 'u1',
          title: 'Test',
          description: '',
          topic: '',
          hashtags: const [],
          isPublic: isPublic,
          mediaState: 'pending_analysis',
          moderationStatus: moderationStatus,
          copyrightProtectionRequested: false,
          copyrightProtectionStatus: 'none',
          analysisStatus: analysisStatus,
          jobStatus: jobStatus,
          appealStatus: appealStatus,
        );
      }

      expect(
        makeStatus(
          moderationStatus: 'approved',
          isPublic: true,
        ).creatorStatusLabel,
        'Đã đăng',
      );
      expect(makeStatus().creatorStatusLabel, 'Đang xử lý');
      expect(
        makeStatus(moderationStatus: 'rejected').creatorStatusLabel,
        'Bị từ chối công khai',
      );
      expect(
        makeStatus(
          analysisStatus: 'completed',
          jobStatus: 'completed',
        ).creatorStatusLabel,
        'Chờ kiểm duyệt',
      );
      expect(
        makeStatus(moderationStatus: 'copyright_restricted').creatorStatusLabel,
        'Tạm khóa bản quyền',
      );
      expect(
        makeStatus(
          moderationStatus: 'copyright_restricted',
          appealStatus: 'pending',
        ).creatorStatusLabel,
        'Đang khiếu nại',
      );
      expect(
        makeStatus(
          analysisStatus: 'failed',
          jobStatus: 'dead_letter',
        ).creatorStatusLabel,
        'Lỗi xử lý',
      );
    });

    test(
      'ProfileRepository hides copyright_restricted and private videos from non-owners',
      () async {
        final db = _InMemoryFirestore();
        db._col(AppConstants.videosCollection)['v_pub'] = {
          'videoId': 'v_pub',
          'authorId': 'creator_a',
          'moderationStatus': 'approved',
          'status': 'active',
          'isPublic': true,
          'videoUri':
              'https://res.cloudinary.com/dbxinpidm/video/upload/v1/pub.mp4',
          'timestamp': 200,
        };
        db._col(AppConstants.videosCollection)['v_restricted'] = {
          'videoId': 'v_restricted',
          'authorId': 'creator_a',
          'moderationStatus': 'copyright_restricted',
          'isPublic': false,
          'videoUri':
              'https://res.cloudinary.com/dbxinpidm/video/upload/v1/secret.mp4',
          'timestamp': 300,
        };

        final profileRepo = ProfileRepository(
          firestore: db,
          database: _FakeRealtimeDb(),
          currentUid: () => 'creator_a',
        );

        final publicList = await profileRepo
            .watchUserVideos('creator_a', viewerUid: 'visitor_b')
            .first;
        expect(publicList.map((e) => e.videoId).toList(), ['v_pub']);

        final nonOwnerCreatorView = await profileRepo
            .watchCreatorVideos('creator_a', viewerUid: 'visitor_b')
            .first;
        expect(nonOwnerCreatorView, isEmpty);

        final ownerCreatorView = await profileRepo
            .watchCreatorVideos('creator_a', viewerUid: 'creator_a')
            .first;
        expect(ownerCreatorView.map((e) => e.videoId).toList(), [
          'v_restricted',
          'v_pub',
        ]);
        expect(ownerCreatorView.first.creatorStatusLabel, 'Tạm khóa bản quyền');
      },
    );

    test(
      'submitCopyrightAppeal and replaceRestrictedVideo write exact Firestore contracts',
      () async {
        final db = _InMemoryFirestore();
        db._col(AppConstants.videosCollection)['vid_hold_1'] = {
          'videoId': 'vid_hold_1',
          'authorId': 'uid_b',
          'username': 'creator_b',
          'title': 'Video bị giữ',
          'copyrightProtectionRequested': true,
          'copyrightProtectionStatus': 'denied',
          'assetVersion': 1,
          'moderationStatus': 'copyright_restricted',
          'isPublic': false,
          'autoDecisionReason': 'Tạm khóa do trùng khớp với video đã đăng ký.',
          'restrictedAtMs': 1700000000000,
          'decisionSource': 'backend_auto_hold',
          'videoUri':
              'https://res.cloudinary.com/dbxinpidm/video/upload/v1/old.mp4',
        };

        final client = _ChunkObservingHttpClient(
          responseBody: jsonEncode({
            'secure_url':
                'https://res.cloudinary.com/dbxinpidm/video/upload/v2/replaced.mp4',
          }),
        );
        final repo = UploadRepository(
          firestore: db,
          cloudinaryService: CloudinaryMediaService(
            cloudName: 'test-cloud',
            uploadPreset: 'test-preset',
            client: client,
          ),
        );
        final fbService = FirebaseCopyrightService(
          firestore: db,
          storage: _FakeStorage(),
          uploadRepository: repo,
        );

        final appeal = await fbService.submitCopyrightAppeal(
          videoId: 'vid_hold_1',
          authorId: 'uid_b',
          authorUsername: 'creator_b',
          assetVersion: 1,
          previousModerationStatus: 'copyright_restricted',
          reason: 'Đây là video tôi tự quay tại vườn nhà.',
          evidenceNote: 'Có bản gốc RAW 4K quay ngày 01/12.',
          evidenceUrl: 'https://drive.google.com/file/d/proof123',
        );

        expect(appeal.status, 'pending');
        expect(
          db.store[AppConstants.copyrightAppealsCollection]?[appeal
              .appealId]?['evidenceUrl'],
          'https://drive.google.com/file/d/proof123',
        );
        expect(
          db.store[AppConstants
              .videosCollection]?['vid_hold_1']?['appealStatus'],
          'pending',
        );
        expect(
          db.store[AppConstants.moderationAuditLogsCollection]?.values.any(
            (l) =>
                l['action'] == 'APPEAL_SUBMITTED' && l['actorUid'] == 'uid_b',
          ),
          isTrue,
        );

        // Giờ thử thay thế video -> assetVersion tăng 1 -> 2, tạo analysis_requests/vid_hold_1_v2
        final replacementFile = _StrictStreamingXFile([
          Uint8List.fromList([1, 2, 3, 4, 5, 6]),
        ], name: 'new_clip.mp4');

        final newVersion = await fbService.replaceRestrictedVideo(
          file: replacementFile,
          videoId: 'vid_hold_1',
          authorId: 'uid_b',
          authorUsername: 'creator_b',
          onProgress: (_) {},
        );

        expect(newVersion, 2);
        final updatedVideo =
            db.store[AppConstants.videosCollection]!['vid_hold_1']!;
        expect(updatedVideo['assetVersion'], 2);
        expect(updatedVideo['replacedFromVersion'], 1);
        expect(updatedVideo['moderationStatus'], 'pending_review');
        expect(updatedVideo['isPublic'], isFalse);
        expect(updatedVideo['mediaState'], 'pending_analysis');
        expect(updatedVideo['analysisStatus'], 'queued');
        expect(updatedVideo['copyrightProtectionStatus'], 'pending_approval');
        expect(updatedVideo['autoDecisionReason'], isNull);
        expect(updatedVideo['restrictedAtMs'], isNull);
        expect(updatedVideo['appealStatus'], 'none');
        expect(
          db.store[AppConstants
              .analysisRequestsCollection]?['vid_hold_1_v2']?['assetVersion'],
          2,
        );
        expect(
          db.store[AppConstants.moderationAuditLogsCollection]?.values.any(
            (l) => l['action'] == 'VIDEO_REPLACED' && l['assetVersion'] == 2,
          ),
          isTrue,
        );
      },
    );

    testWidgets(
      'VideoCopyrightDetailSheet renders reason, timestamp, appeal form & replacement',
      (tester) async {
        await loadEvidenceFonts(tester);
        final db = _InMemoryFirestore();
        db._col(AppConstants.videosCollection)['vid_ui_1'] = {
          'videoId': 'vid_ui_1',
          'authorId': 'uid_owner',
          'username': 'nong_dan_a',
          'title': 'Video vườn sầu riêng',
          'assetVersion': 1,
          'moderationStatus': 'copyright_restricted',
          'isPublic': false,
          'autoDecisionReason':
              'Trùng khớp tệp video đã được bảo vệ bản quyền.',
          'restrictedAtMs': 1733385600000,
          'videoUri':
              'https://res.cloudinary.com/dbxinpidm/video/upload/v1/old.mp4',
        };

        final client = _ChunkObservingHttpClient(
          responseBody: jsonEncode({
            'secure_url':
                'https://res.cloudinary.com/dbxinpidm/video/upload/v2/new.mp4',
          }),
        );
        final repo = UploadRepository(
          firestore: db,
          cloudinaryService: CloudinaryMediaService(
            cloudName: 'test-cloud',
            uploadPreset: 'test-preset',
            client: client,
          ),
        );
        final fbService = FirebaseCopyrightService(
          firestore: db,
          storage: _FakeStorage(),
          uploadRepository: repo,
        );

        final videoStatus = FirebaseCopyrightService.mapVideoDoc(
          'vid_ui_1',
          db._col(AppConstants.videosCollection)['vid_ui_1']!,
        );

        final evidenceKey = GlobalKey();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              firebaseCopyrightServiceProvider.overrideWithValue(fbService),
            ],
            child: MaterialApp(
              home: RepaintBoundary(
                key: evidenceKey,
                child: Scaffold(
                  backgroundColor: const Color(0xFF14151A),
                  body: VideoCopyrightDetailSheet(
                    initialVideo: videoStatus,
                    viewerUid: 'uid_owner',
                    viewerUsername: 'nong_dan_a',
                    onPickReplacementVideo: () async => _StrictStreamingXFile([
                      Uint8List.fromList([9, 8, 7, 6]),
                    ]),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Video vườn sầu riêng'), findsOneWidget);
        expect(find.text('Tạm khóa bản quyền'), findsOneWidget);
        expect(
          find.textContaining('Trùng khớp tệp video đã được bảo vệ bản quyền.'),
          findsOneWidget,
        );
        expect(find.textContaining('Thời điểm quyết định:'), findsOneWidget);
        expect(find.text('Gửi khiếu nại'), findsOneWidget);
        expect(find.text('Thay thế video'), findsOneWidget);

        // Mở form khiếu nại & gửi bằng chứng
        await tester.ensureVisible(find.text('Gửi khiếu nại'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gửi khiếu nại'));
        await tester.pumpAndSettle();

        expect(find.text('Cung cấp bằng chứng quyền sử dụng'), findsOneWidget);
        await tester.enterText(
          find.byType(TextField).at(0),
          'Tôi là tác giả gốc của video này',
        );
        await tester.enterText(
          find.byType(TextField).at(1),
          'Bản gốc quay bằng điện thoại ngày 01/12',
        );
        await tester.drag(find.byType(ListView), const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Gửi đơn khiếu nại'));
        await tester.pumpAndSettle();

        expect(db.store[AppConstants.copyrightAppealsCollection]?.length, 1);
        expect(
          find.textContaining('Đã gửi khiếu nại và bằng chứng quyền sử dụng'),
          findsOneWidget,
        );

        // Thử thay thế video từ chính màn hình chi tiết
        await tester.drag(find.byType(ListView), const Offset(0, -250));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Thay thế video'));
        await tester.pumpAndSettle();

        expect(
          db.store[AppConstants.videosCollection]?['vid_ui_1']?['assetVersion'],
          2,
        );
        expect(
          db.store[AppConstants
              .analysisRequestsCollection]?['vid_ui_1_v2']?['status'],
          'requested',
        );
        await tester.scrollUntilVisible(
          find.text('Phiên bản video: v2'),
          -200,
          scrollable: find.byType(Scrollable).first,
          maxScrolls: 30,
        );
        await tester.pumpAndSettle();
        expect(find.text('Phiên bản video: v2'), findsOneWidget);
        await captureEvidence(
          tester,
          evidenceKey,
          'flutter-copyright-replacement-widget.png',
        );
      },
    );
  });
}
