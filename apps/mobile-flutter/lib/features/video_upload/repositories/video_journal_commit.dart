import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../farm_journal/models/journal_write_contract.dart';

/// Creating a journal link and fencing its parent happen in the same commit.
/// Journal deletion can then detect a new link rather than leaving an orphan.
Future<void> commitVideoWithJournal({
  required FirebaseFirestore firestore,
  required String videoId,
  required String authorId,
  required Map<String, dynamic> data,
  bool create = false,
  Map<String, dynamic>? analysisRequest,
  Map<String, dynamic>? expectedMetadata,
  int? expectedAssetVersion,
  String? Function()? currentUid,
}) async {
  final identity = currentUid ?? () => FirebaseAuth.instance.currentUser?.uid;
  void requireActor() {
    if (authorId.isEmpty || identity() != authorId)
      throw StateError('Phiên đăng nhập đã thay đổi.');
  }

  requireActor();
  if (!RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(videoId))
    throw StateError('Mã video không hợp lệ.');
  const editable = {
    'description',
    'taggedProductIds',
    'hashtags',
    'topic',
    'isSponsored',
    'crop',
    'growthStage',
    'region',
    'relatedJournalId',
  };
  if (!create && data.keys.any((key) => !editable.contains(key)))
    throw StateError(
      'Không được sửa trường kiểm duyệt hoặc phiên bản video tại đây.',
    );
  if (create &&
      (data['authorId'] != authorId ||
          data['assetVersion'] is! int ||
          (data['assetVersion'] as int) < 1))
    throw StateError('Chủ sở hữu hoặc phiên bản video không hợp lệ.');
  final video = firestore.collection('videos').doc(videoId);
  if (create) {
    // Missing video documents cannot be directly read under the deployed
    // owner/public Rules. Restrict the existence query to this author instead.
    final previous = await firestore
        .collection('videos')
        .where('authorId', isEqualTo: authorId)
        .where(FieldPath.documentId, isEqualTo: videoId)
        .get(const GetOptions(source: Source.server));
    requireActor();
    if (previous.docs.isNotEmpty) {
      throw StateError('Video đã tồn tại. Hãy mở video trước khi thử lại.');
    }
  }
  await firestore.runTransaction((tx) async {
    final existing = create ? null : await tx.get(video);
    requireActor();
    if (!create && !existing!.exists)
      throw StateError(
        'Video đã thay đổi hoặc không còn tồn tại. Hãy tải lại.',
      );
    if (!create && existing!.data()?['authorId'] != authorId)
      throw StateError('Không có quyền sửa video.');
    if (!create &&
        ((expectedAssetVersion != null &&
                (existing!.data()?['assetVersion'] ?? 1) !=
                    expectedAssetVersion) ||
            (expectedMetadata != null &&
                !JournalWriteContract.matches(
                  existing!.data()!,
                  expectedMetadata,
                  expectedMetadata.keys,
                ))))
      throw StateError('Video đã thay đổi. Hãy mở lại trước khi lưu.');
    final oldLink = existing?.data()?['relatedJournalId'];
    final link = data.containsKey('relatedJournalId')
        ? data['relatedJournalId']
        : oldLink;
    DocumentReference<Map<String, dynamic>>? parent;
    Map<String, dynamic>? parentData;
    if (link != null && link != '' && (create || link != oldLink)) {
      if (link is! String || !RegExp(r'^[A-Za-z0-9_-]{1,128}$').hasMatch(link))
        throw StateError('Mã nhật ký liên kết không hợp lệ.');
      parent = firestore.collection('journals').doc(link);
      final journal = await tx.get(parent);
      requireActor();
      parentData = journal.data();
      if (parentData == null || parentData['ownerId'] != authorId)
        throw StateError(
          'Chỉ liên kết nhật ký mùa vụ hiện có thuộc tài khoản của bạn.',
        );
    }
    if (create) {
      tx.set(video, data);
    } else {
      tx.update(video, data);
    }
    if (analysisRequest != null) {
      final requestId = analysisRequest['requestId'];
      if (!create ||
          analysisRequest['videoId'] != videoId ||
          analysisRequest['authorId'] != authorId ||
          analysisRequest['assetVersion'] != data['assetVersion'] ||
          requestId != '${videoId}_v${data['assetVersion']}')
        throw StateError('Yêu cầu phân tích không khớp video hoặc phiên bản.');
      tx.set(
        firestore.collection('analysis_requests').doc(requestId as String),
        analysisRequest,
      );
    }
    if (parent != null && parentData != null)
      tx.update(parent, {
        'mutationRevision': JournalWriteContract.revision(parentData) + 1,
      });
  });
}
