import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../core/constants/app_constants.dart';

/// Every public feed query proves these constraints to Firestore Rules.
/// Missing legacy access fields are deliberately not assumed public/approved.
Query<Map<String, dynamic>> publicVideoFeedQuery(
  FirebaseFirestore firestore, {
  List<String>? authorIds,
  bool ordered = true,
  int pageSize = AppConstants.videoFeedLimit,
  DocumentSnapshot<Map<String, dynamic>>? startAfter,
}) {
  Query<Map<String, dynamic>> query = firestore
      .collection(AppConstants.videosCollection)
      .where('isPublic', isEqualTo: true)
      .where('moderationStatus', isEqualTo: 'approved')
      .where('status', isEqualTo: 'active');
  if (authorIds != null) {
    if (authorIds.isEmpty || authorIds.length > 30) {
      throw ArgumentError('An author query needs between 1 and 30 UIDs.');
    }
    query = query.where('authorId', whereIn: authorIds);
  }
  if (ordered) query = query.orderBy('timestamp', descending: true);
  if (startAfter != null) query = query.startAfterDocument(startAfter);
  return query.limit(pageSize.clamp(1, 50));
}
