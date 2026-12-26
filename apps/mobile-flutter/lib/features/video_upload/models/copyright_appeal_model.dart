/// Mô hình đơn khiếu nại bản quyền ánh xạ từ collection `copyright_appeals/{appealId}`.
class CopyrightAppealModel {
  final String appealId;
  final String videoId;
  final String authorId;
  final String authorUsername;
  final int assetVersion;
  final String reason;
  final String evidenceNote;
  final String evidenceUrl;
  final String status; // 'pending' | 'approved' | 'rejected'
  final String? decisionReason;
  final String? exemptionNote;
  final String? reviewedBy;
  final String? reviewedByUid;
  final int? reviewedAtMs;
  final int createdAtMs;
  final int updatedAtMs;

  const CopyrightAppealModel({
    required this.appealId,
    required this.videoId,
    required this.authorId,
    this.authorUsername = '',
    this.assetVersion = 1,
    required this.reason,
    this.evidenceNote = '',
    this.evidenceUrl = '',
    required this.status,
    this.decisionReason,
    this.exemptionNote,
    this.reviewedBy,
    this.reviewedByUid,
    this.reviewedAtMs,
    required this.createdAtMs,
    required this.updatedAtMs,
  });

  bool get isPending => status == 'pending';
  bool get isApproved => status == 'approved';
  bool get isRejected => status == 'rejected';

  String get displayStatusLabel {
    switch (status) {
      case 'approved':
        return 'Khiếu nại được chấp nhận';
      case 'rejected':
        return 'Khiếu nại bị từ chối';
      case 'pending':
      default:
        return 'Đang khiếu nại';
    }
  }

  factory CopyrightAppealModel.fromMap(
    Map<String, dynamic> data, [
    String? docId,
  ]) {
    return CopyrightAppealModel(
      appealId: (data['appealId'] ?? docId ?? '').toString(),
      videoId: (data['videoId'] ?? '').toString(),
      authorId: (data['authorId'] ?? '').toString(),
      authorUsername: (data['authorUsername'] ?? '').toString(),
      assetVersion: (data['assetVersion'] as num?)?.toInt() ?? 1,
      reason: (data['reason'] ?? '').toString(),
      evidenceNote: (data['evidenceNote'] ?? '').toString(),
      evidenceUrl: (data['evidenceUrl'] ?? '').toString(),
      status: (data['status'] ?? 'pending').toString(),
      decisionReason: data['decisionReason']?.toString(),
      exemptionNote: data['exemptionNote']?.toString(),
      reviewedBy: data['reviewedBy']?.toString(),
      reviewedByUid: data['reviewedByUid']?.toString(),
      reviewedAtMs: (data['reviewedAtMs'] as num?)?.toInt(),
      createdAtMs: (data['createdAtMs'] as num?)?.toInt() ?? 0,
      updatedAtMs: (data['updatedAtMs'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'appealId': appealId,
        'videoId': videoId,
        'authorId': authorId,
        'authorUsername': authorUsername,
        'assetVersion': assetVersion,
        'reason': reason,
        'evidenceNote': evidenceNote,
        'evidenceUrl': evidenceUrl,
        'status': status,
        'decisionReason': decisionReason,
        'exemptionNote': exemptionNote,
        'reviewedBy': reviewedBy,
        'reviewedByUid': reviewedByUid,
        'reviewedAtMs': reviewedAtMs,
        'createdAtMs': createdAtMs,
        'updatedAtMs': updatedAtMs,
      };
}
