// ignore_for_file: prefer_initializing_formals

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_database/firebase_database.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import '../../../core/constants/app_constants.dart';
import '../../video_feed/repositories/video_repository.dart';
import '../models/comment_model.dart';

/// Repository quản lý bình luận trên Firestore & Realtime Database
class CommentRepository {
  final FirebaseFirestore _firestore;
  final FirebaseDatabase _database;
  final String? Function() _currentUid;

  CommentRepository({
    required FirebaseFirestore firestore,
    required FirebaseDatabase database,
    String? Function()? currentUid,
  }) : _firestore = firestore,
       _database = database,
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
    final created = await _firestore.runTransaction((tx) async {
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
      DocumentReference<Map<String, dynamic>>? parentRef;
      Map<String, dynamic>? parent;
      if (comment.parentId.isNotEmpty) {
        parentRef = _firestore
            .collection(AppConstants.commentsCollection)
            .doc(comment.parentId);
        final snapshot = await tx.get(parentRef);
        parent = snapshot.data();
        if (parent == null || parent['videoId'] != comment.videoId) {
          throw StateError('Bình luận được trả lời không còn hợp lệ.');
        }
      }
      tx.set(commentRef, comment.toMap());
      tx.update(videoRef, {
        'totalComments':
            ((video.data()?['totalComments'] as num?)?.toInt() ?? 0) + 1,
      });
      if (parentRef != null) {
        tx.update(parentRef, {
          'totalReplies': ((parent?['totalReplies'] as num?)?.toInt() ?? 0) + 1,
          'replyIds': FieldValue.arrayUnion([comment.commentId]),
        });
      }
      return true;
    });
    if (!created) return;
    if (comment.parentId.isNotEmpty &&
        repliedCommentAuthorId != null &&
        repliedCommentAuthorId.isNotEmpty &&
        repliedCommentAuthorId != comment.authorId) {
      await _pushCommentNotification(
        targetUid: repliedCommentAuthorId,
        fromUsername: currentUsername,
        videoId: comment.videoId,
      );
    }

    // 3. Gửi thông báo bình luận đến chủ video (nếu người bình luận không phải chủ video)
    if (authorVideoId != comment.authorId) {
      await _pushCommentNotification(
        targetUid: authorVideoId,
        fromUsername: currentUsername,
        videoId: comment.videoId,
      );
    }

    // 5. Ghi nhận sở thích (Comment weight: 3)
    try {
      final videoDoc = await videoRef.get();
      final hashtags = (videoDoc.data()?['hashtags'] as List?)
          ?.map((e) => e.toString())
          .toList();
      await VideoRepository(
        firestore: _firestore,
        database: _database,
      ).recordInterest(tags: hashtags, currentUid: comment.authorId, weight: 3);
    } catch (error) {
      debugPrint(
        'Comment acknowledged; interest signal failed: ${error.runtimeType}',
      );
    }
  }

  /// Gửi thông báo bình luận qua Realtime Database
  Future<void> _pushCommentNotification({
    required String targetUid,
    required String fromUsername,
    required String videoId,
  }) async {
    try {
      final notifRef = _database
          .ref(AppConstants.notificationsPath)
          .child(targetUid)
          .push();

      await notifRef.set({
        'fromUsername': fromUsername.isNotEmpty ? fromUsername : 'Ai đó',
        'action': AppConstants.actionComment,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'videoId': videoId,
      });
    } catch (error) {
      debugPrint(
        'Comment acknowledged; notification failed: ${error.runtimeType}',
      );
    }
  }

  /// Thích hoặc Bỏ thích bình luận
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
      tx.delete(ref);
      if (video.exists) {
        tx.update(videoRef, {
          'totalComments':
              (((video.data()?['totalComments'] as num?)?.toInt() ?? 0) - 1)
                  .clamp(0, 2147483647),
        });
      }
      if (parent?.exists == true) {
        tx.update(parentRef!, {
          'totalReplies':
              (((parent!.data()?['totalReplies'] as num?)?.toInt() ?? 0) - 1)
                  .clamp(0, 2147483647),
          'replyIds': FieldValue.arrayRemove([commentId]),
        });
      }
    });
  }
}
