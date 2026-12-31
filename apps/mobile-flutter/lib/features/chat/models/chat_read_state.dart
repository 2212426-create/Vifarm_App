/// Return a read preview only when its latest message was in the viewed snapshot.
/// Otherwise leave the newer arrival unread. Preserve pin and other user settings.
Map<String, dynamic>? readPreviewForMessages(
  Object? value,
  Set<String> viewedIds,
) {
  if (value is! Map || !viewedIds.contains(value['messageId'])) return null;
  return {...Map<String, dynamic>.from(value), 'isRead': true};
}

bool groupMessageIsRead(Map<String, dynamic>? message, String viewerId) {
  if (message == null || message['senderId'] == viewerId) return true;
  final seen = message['seenBy'];
  final marker = seen is Map ? seen[viewerId] : null;
  return marker is num && marker > 0;
}
