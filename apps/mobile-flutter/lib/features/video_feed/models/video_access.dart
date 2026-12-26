enum VideoAccess { allowed, private, moderated, deleted }

/// Conservative presentation policy. Server Rules remain authoritative.
VideoAccess videoAccess(Map<String, dynamic> data, String? viewerUid) {
  if (data['status'] == 'deleted' || data['isDeleted'] == true) {
    return VideoAccess.deleted;
  }
  if (data['status'] != 'active' ||
      ![null, 'validated', 'ready', 'published'].contains(data['mediaState'])) {
    return VideoAccess.moderated;
  }
  if (data['moderationStatus'] != 'approved') return VideoAccess.moderated;
  if (data['isPublic'] != true && data['authorId'] != viewerUid) {
    return VideoAccess.private;
  }
  return VideoAccess.allowed;
}

String videoAccessMessage(VideoAccess access) => switch (access) {
  VideoAccess.allowed => '',
  VideoAccess.private => 'Bạn không có quyền xem video này.',
  VideoAccess.moderated => 'Video đang bị hạn chế kiểm duyệt.',
  VideoAccess.deleted => 'Video đã bị xóa.',
};
