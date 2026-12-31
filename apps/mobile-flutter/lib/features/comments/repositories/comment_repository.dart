// ignore_for_file: prefer_initializing_formals

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../../core/constants/app_constants.dart';
import '../models/comment_model.dart';
import '../../video_feed/models/video_access.dart';

/// Repository quản lý bình luận trên Firestore & Realtime Database
class CommentRepository {
  final FirebaseFirestore _firestore;
  final String? Function() _currentUid;

  CommentRepository({
    required FirebaseFirestore firestore,
    required FirebaseDatabase database,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _currentUid =
           currentUid ?? (() => FirebaseAuth.instance.currentUser?.uid);

  /// Stream danh sách bình luận thô của một video
  Stream<List<CommentModel>> watchComments(String videoId) {
    return _firestore
        .collection(AppConstants.commentsCollection)
        .where('videoId', isEqualTo: videoId)
        .limit(150)
        .snapshots()
        .map((snapshot) {
          return snapshot.docs
              .map((doc) => CommentModel.fromMap(doc.data()))
              .toList();
        });
  }

  /// Đăng bình luận mới hoặc phản hồi
  Future<void> postComment({
    required CommentModel comment,
    required String authorVideoId,
    required String currentUsername,
    String? repliedCommentAuthorId,
  }) async {
    if (_currentUid() != comment.authorId || comment.content.trim().isEmpty) {
      throw StateError('Không có quyền đăng bình luận hoặc nội dung trống.');
    }
    final commentRef = _firestore
        .collection(AppConstants.commentsCollection)
        .doc(comment.commentId);
    final videoRef = _firestore
        .collection(AppConstants.videosCollection)
        .doc(comment.videoId);
    final eventRef = _firestore.collection('social_events').doc();
    await _firestore.runTransaction((tx) async {
      final existing = await tx.get(commentRef);
      if (existing.exists) {
        final previous = existing.data()!;
        if (previous['authorId'] != comment.authorId ||
            previous['videoId'] != comment.videoId ||
            previous['content'] != comment.content ||
            previous['parentId'] != comment.parentId) {
          throw StateError('Mã bình luận đã được sử dụng cho nội dung khác.');
        }
        return false;
      }
      final video = await tx.get(videoRef);
      if (!video.exists) throw StateError('Video không còn tồn tại.');
      if (_currentUid() != comment.authorId ||
          video.data()?['isPublic'] != true ||
          videoAccess(video.data()!, comment.authorId) != VideoAccess.allowed) {
        throw StateError('Video chưa đủ điều kiện công khai; không thể đăng bình luận.');
      }
      DocumentReference<Map<String, dynamic>>? parentRef;
      Map<String, dynamic>? parent;
      if (comment.parentId.isNotEmpty) {
        parentRef = _firestore
            .collection(AppConstants.commentsCollection)
            .doc(comment.parentId);
        final snapshot = await tx.get(parentRef);
        parent = snapshot.data();
        if (parent == null ||
            parent['isDeleted'] == true ||
            parent['parentId'] != '' ||
            parent['videoId'] != comment.videoId) {
          throw StateError('Bình luận được trả lời không còn hợp lệ.');
        }
      }
      final targetUid = video.data()!['authorId'];
      tx.set(commentRef, {
        ...comment.toMap(),
        'isDeleted': false,
        if (targetUid != comment.authorId) 'notificationEventId': eventRef.id,
      });
      if (targetUid != comment.authorId)
        tx.set(eventRef, {
          'actorUid': comment.authorId,
          'targetUid': targetUid,
          'type': 'comment',
          'status': 'pending',
          'createdAt': FieldValue.serverTimestamp(),
          'videoId': comment.videoId,
          'commentId': comment.commentId,
        });
      tx.update(videoRef, {
        'lastCommentId': comment.commentId,
        'totalComments':
            ((video.data()?['totalComments'] as num?)?.toInt() ?? 0) + 1,
      });
      if (parentRef != null) {
        tx.update(parentRef, {
          'lastReplyId': comment.commentId,
          'totalReplies': ((parent?['totalReplies'] as num?)?.toInt() ?? 0) + 1,
          'replyIds': FieldValue.arrayUnion([comment.commentId]),
        });
      }
      return true;
    });
  }

  Future<void> toggleCommentLike({
    required String commentId,
    required String currentUid,
    required bool isLiked,
  }) async {
    final likeRef = _firestore.collection('comment_likes').doc(commentId);
    final commentRef = _firestore
        .collection(AppConstants.commentsCollection)
        .doc(commentId);

    if (_currentUid() != currentUid) {
      throw StateError('Không có quyền Like bình luận.');
    }
    await _firestore.runTransaction((tx) async {
      final likes = await tx.get(likeRef);
      if ((likes.data()?[currentUid] == true) == isLiked) return;
      final comment = await tx.get(commentRef);
      if (!comment.exists) throw StateError('Bình luận không còn tồn tại.');
      tx.set(likeRef, {
        currentUid: isLiked ? true : FieldValue.delete(),
      }, SetOptions(merge: true));
      tx.update(commentRef, {
        'totalLikes':
            (((comment.data()?['totalLikes'] as num?)?.toInt() ?? 0) +
                    (isLiked ? 1 : -1))
                .clamp(0, 2147483647),
      });
    });
  }

  /// Stream theo dõi trạng thái Like của bình luận
  Stream<Map<String, dynamic>> watchCommentLikesState(String commentId) {
    return _firestore
        .collection('comment_likes')
        .doc(commentId)
        .snapshots()
        .map((snapshot) {
          if (!snapshot.exists || snapshot.data() == null) {
            return {'users': <String, dynamic>{}, 'count': 0};
          }
          final data = snapshot.data()!;
          // Đếm số lượng key có giá trị true
          final count = data.values.where((v) => v == true).length;
          return {'users': data, 'count': count};
        });
  }

  /// Only the author may edit content; counters and thread metadata are intact.
  Future<void> editComment({
    required String commentId,
    required String videoId,
    required String expectedContent,
    required String content,
  }) async {
    final uid = _currentUid();
    final text = content.trim();
    if (uid == null || commentId.isEmpty || videoId.isEmpty) {
      throw StateError('Vui lòng đăng nhập đúng tài khoản.');
    }
    if (text.isEmpty || text.length > 4000) {
      throw StateError('Bình luận phải có từ 1 đến 4000 ký tự.');
    }
    final target = _firestore
        .collection(AppConstants.commentsCollection)
        .doc(commentId);
    await _firestore.runTransaction((tx) async {
      final data = (await tx.get(target)).data();
      if (_currentUid() != uid ||
          data == null ||
          data['authorId'] != uid ||
          data['videoId'] != videoId ||
          data['isDeleted'] == true) {
        throw StateError('Không còn quyền sửa bình luận này.');
      }
      if (data['content'] == text) return; // Acknowledged retry, no new write.
      if (data['content'] != expectedContent) {
        throw StateError('Bình luận đã thay đổi. Hãy mở lại trước khi sửa.');
      }
      tx.update(target, {'content': text});
    });
  }

  /// Xóa bình luận
  Future<void> deleteComment({
    required String commentId,
    required String videoId,
    String? parentId,
  }) async {
    final ref = _firestore
        .collection(AppConstants.commentsCollection)
        .doc(commentId);
    await _firestore.runTransaction((tx) async {
      final current = await tx.get(ref);
      if (!current.exists) return;
      final data = current.data()!;
      if (data['authorId'] != _currentUid() || data['videoId'] != videoId) {
        throw StateError('Không có quyền xóa bình luận.');
      }
      final videoRef = _firestore
          .collection(AppConstants.videosCollection)
          .doc(videoId);
      final video = await tx.get(videoRef);
      final storedParent = data['parentId'] as String? ?? '';
      final parentRef = storedParent.isEmpty
          ? null
          : _firestore
                .collection(AppConstants.commentsCollection)
                .doc(storedParent);
      final parent = parentRef == null ? null : await tx.get(parentRef);
      if (data['isDeleted'] == true) return;
      tx.update(ref, {
        'isDeleted': true,
        'content': '',
        'deletedAt': FieldValue.serverTimestamp(),
      });
      if (video.exists) {
        tx.update(videoRef, {
          'lastCommentId': commentId,
          'totalComments':
              (((video.data()?['totalComments'] as num?)?.toInt() ?? 0) - 1)
                  .clamp(0, 2147483647),
        });
      }
      if (parent?.exists == true) {
        tx.update(parentRef!, {
          'lastReplyId': commentId,
          'totalReplies':
              (((parent!.data()?['totalReplies'] as num?)?.toInt() ?? 0) - 1)
                  .clamp(0, 2147483647),
          'replyIds': FieldValue.arrayRemove([commentId]),
        });
      }
    });
  }
}
