/// Model thông báo - ánh xạ từ Realtime Database node "Notifications/{userId}/{notificationId}"
/// Port từ Notification.java trong Android project
class NotificationModel {
  final String notificationId;
  final String fromUsername;
  final String
  action; // "0": Follow, "1": Comment, "2": Like, "3": Chat, "APPEAL_REQUEST|..."
  final int timestamp;
  final String? videoId;
  final bool isRead;
  final String? orderId;
  final String? quoteId;
  final String? storeId;
  final String? fromUid;
  final String? roomId;
  final int? assetVersion;

  bool get isModerationDecision => const {
    'video_approved',
    'video_rejected',
    'video_appeal_approved',
    'video_appeal_rejected',
  }.contains(action);

  /// Resolve before marking read. A display name or unrelated ID field is not
  /// enough to acknowledge an unresolvable legacy notification.
  String? get targetLocation {
    if (isModerationDecision) return moderationVideoLocation;
    if (action == 'order' && orderId?.isNotEmpty == true)
      return '/orders/${Uri.encodeComponent(orderId!)}';
    if (const [
          'store_approved',
          'store_needs_changes',
          'store_rejected',
          'store_review',
        ].contains(action) &&
        storeId?.isNotEmpty == true)
      return action == 'store_approved'
          ? '/store/${Uri.encodeComponent(storeId!)}'
          : '/store/register';
    if (const [
          'quote_requested',
          'quote_quoted',
          'quote_accepted',
          'quote_rejected',
        ].contains(action) &&
        quoteId?.isNotEmpty == true)
      return Uri(
        path: '/quote-requests',
        queryParameters: {'quoteId': quoteId!},
      ).toString();
    if (action == '0') return followProfileLocation;
    if (action == '3' && fromUid?.isNotEmpty == true)
      return '/chat/${Uri.encodeComponent(fromUid!)}';
    if (action.startsWith('APPEAL_REQUEST')) return '/my-copyright-videos';
    if (const ['1', '2'].contains(action) && videoId?.isNotEmpty == true)
      return '/video/${Uri.encodeComponent(videoId!)}${action == '1' ? '?showComments=true' : ''}';
    return null;
  }

  String? get moderationVideoLocation {
    if (!isModerationDecision ||
        videoId == null ||
        videoId!.isEmpty ||
        assetVersion == null ||
        assetVersion! < 1)
      return null;
    return Uri(
      path: '/my-copyright-videos',
      queryParameters: {'videoId': videoId!, 'assetVersion': '$assetVersion'},
    ).toString();
  }

  /// Resolve only the stored actor UID. Legacy display names are never IDs.
  String? get followProfileLocation {
    final actor = fromUid;
    if (action != '0' || actor == null || actor.isEmpty) return null;
    return '/user/${Uri.encodeComponent(actor)}';
  }

  NotificationModel({
    this.notificationId = '',
    required this.fromUsername,
    required this.action,
    required this.timestamp,
    this.videoId,
    this.isRead = false,
    this.orderId,
    this.quoteId,
    this.storeId,
    this.fromUid,
    this.roomId,
    this.assetVersion,
  });

  static String? _scalar(Object? value) {
    if (value is! String && !(value is num && value.isFinite)) return null;
    final text = value.toString().trim();
    return text.isEmpty ? null : text;
  }

  static List<NotificationModel> parseSnapshot(Object? value) {
    if (value == null) return [];
    if (value is! Map)
      throw const FormatException('Dữ liệu thông báo không hợp lệ.');
    final result = <NotificationModel>[];
    for (final entry in value.entries) {
      if (entry.key is! String ||
          (entry.key as String).isEmpty ||
          entry.value is! Map) {
        throw const FormatException('Bản ghi thông báo không hợp lệ.');
      }
      result.add(
        NotificationModel.fromMap(entry.value as Map, id: entry.key as String),
      );
    }
    result.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    return result;
  }

  factory NotificationModel.fromMap(
    Map<dynamic, dynamic> map, {
    String id = '',
  }) {
    final timestampVal = map['timestamp'];
    final int timestamp = timestampVal is num && timestampVal.isFinite
        ? timestampVal.toInt()
        : (int.tryParse(timestampVal?.toString() ?? '') ?? 0);

    return NotificationModel(
      notificationId: id,
      fromUsername: _scalar(map['fromUsername']) ?? '',
      action: _scalar(map['action']) ?? '',
      timestamp: timestamp,
      videoId: _scalar(map['videoId']),
      isRead: map['isRead'] == true,
      orderId: _scalar(map['orderId']),
      quoteId: _scalar(map['quoteId']),
      storeId: _scalar(map['storeId']),
      fromUid: _scalar(map['fromUid']),
      roomId: _scalar(map['roomId']),
      assetVersion:
          map['assetVersion'] is num &&
              (map['assetVersion'] as num).isFinite &&
              map['assetVersion'] >= 1 &&
              map['assetVersion'] <= 9007199254740991 &&
              map['assetVersion'] ==
                  (map['assetVersion'] as num).truncateToDouble()
          ? (map['assetVersion'] as num).toInt()
          : null,
    );
  }

  Map<String, dynamic> toMap() => {
    'fromUsername': fromUsername,
    'action': action,
    'timestamp': timestamp,
    'videoId': videoId,
    'isRead': isRead,
    if (orderId != null) 'orderId': orderId,
    if (quoteId != null) 'quoteId': quoteId,
    if (storeId != null) 'storeId': storeId,
    if (fromUid != null) 'fromUid': fromUid,
    if (roomId != null) 'roomId': roomId,
    if (assetVersion != null) 'assetVersion': assetVersion,
  };

  NotificationModel copyWith({
    String? notificationId,
    String? fromUsername,
    String? action,
    int? timestamp,
    String? videoId,
    String? orderId,
    String? quoteId,
    String? storeId,
    String? fromUid,
    String? roomId,
    int? assetVersion,
  }) {
    return NotificationModel(
      notificationId: notificationId ?? this.notificationId,
      fromUsername: fromUsername ?? this.fromUsername,
      action: action ?? this.action,
      timestamp: timestamp ?? this.timestamp,
      videoId: videoId ?? this.videoId,
      isRead: isRead,
      orderId: orderId ?? this.orderId,
      quoteId: quoteId ?? this.quoteId,
      storeId: storeId ?? this.storeId,
      fromUid: fromUid ?? this.fromUid,
      roomId: roomId ?? this.roomId,
      assetVersion: assetVersion ?? this.assetVersion,
    );
  }
}
