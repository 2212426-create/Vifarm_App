import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';

class UploadDraft {
  final String description;
  final String? topic, crop;
  final bool isCopyrightProtected, isSponsored, allowDownload, isDalatCampaign;
  final int updatedAtMs;
  const UploadDraft({
    required this.description,
    this.topic,
    this.crop,
    this.isCopyrightProtected = false,
    this.isSponsored = false,
    this.allowDownload = true,
    this.isDalatCampaign = false,
    required this.updatedAtMs,
  });
  Map<String, dynamic> toMap() => {
    'description': description,
    'topic': topic,
    'crop': crop,
    'isCopyrightProtected': isCopyrightProtected,
    'isSponsored': isSponsored,
    'allowDownload': allowDownload,
    'isDalatCampaign': isDalatCampaign,
    'updatedAtMs': updatedAtMs,
  };
  factory UploadDraft.fromMap(Map<String, dynamic> d) => UploadDraft(
    description: d['description'] as String,
    topic: d['topic'] as String?,
    crop: d['crop'] as String?,
    isCopyrightProtected: d['isCopyrightProtected'] == true,
    isSponsored: d['isSponsored'] == true,
    allowDownload: d['allowDownload'] != false,
    isDalatCampaign: d['isDalatCampaign'] == true,
    updatedAtMs: d['updatedAtMs'] as int,
  );
}

class PendingUploadRecovery {
  final String videoId, filePath, description;
  final bool isCopyrightProtected;
  final int updatedAtMs;
  const PendingUploadRecovery({
    required this.videoId,
    required this.filePath,
    required this.description,
    required this.isCopyrightProtected,
    required this.updatedAtMs,
  });
  Map<String, dynamic> toMap() => {
    'videoId': videoId,
    'filePath': filePath,
    'description': description,
    'isCopyrightProtected': isCopyrightProtected,
    'updatedAtMs': updatedAtMs,
  };
  factory PendingUploadRecovery.fromMap(Map<String, dynamic> d) =>
      PendingUploadRecovery(
        videoId: d['videoId'] as String,
        filePath: d['filePath'] as String,
        description: d['description'] as String,
        isCopyrightProtected: d['isCopyrightProtected'] == true,
        updatedAtMs: d['updatedAtMs'] as int,
      );
}

/// Drafts are local metadata, never an analysis result or an upload authorization.
/// Every call requires the account scope captured by the caller before awaiting.
class UploadDraftPersistence {
  static String _key(String ownerUid, String kind) {
    if (ownerUid.isEmpty) throw ArgumentError('Account scope required');
    return 'vifarm.upload.v1.${Uri.encodeComponent(ownerUid)}.$kind';
  }

  static Future<void> saveDraft(
    UploadDraft d, {
    required String ownerUid,
  }) async => (await SharedPreferences.getInstance()).setString(
    _key(ownerUid, 'draft'),
    jsonEncode(d.toMap()),
  );
  static Future<UploadDraft?> loadDraft({required String ownerUid}) async {
    final value = (await SharedPreferences.getInstance()).getString(
      _key(ownerUid, 'draft'),
    );
    try {
      return value == null
          ? null
          : UploadDraft.fromMap(jsonDecode(value) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearDraft({required String ownerUid}) async =>
      (await SharedPreferences.getInstance()).remove(_key(ownerUid, 'draft'));
  static Future<void> savePendingRecovery(
    PendingUploadRecovery d, {
    required String ownerUid,
  }) async => (await SharedPreferences.getInstance()).setString(
    _key(ownerUid, 'recovery'),
    jsonEncode(d.toMap()),
  );
  static Future<PendingUploadRecovery?> loadPendingRecovery({
    required String ownerUid,
  }) async {
    final value = (await SharedPreferences.getInstance()).getString(
      _key(ownerUid, 'recovery'),
    );
    try {
      return value == null
          ? null
          : PendingUploadRecovery.fromMap(
              jsonDecode(value) as Map<String, dynamic>,
            );
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearPendingRecovery({required String ownerUid}) async =>
      (await SharedPreferences.getInstance()).remove(
        _key(ownerUid, 'recovery'),
      );
}
