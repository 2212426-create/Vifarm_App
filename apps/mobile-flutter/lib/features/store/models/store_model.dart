import '../../../core/utils/text_utils.dart';

/// Model Lịch Sử Xét Duyệt Hồ Sơ Gian Hàng
class StoreAuditLog {
  final int version;
  final String status; // 'pending' | 'needs_changes' | 'approved' | 'rejected'
  final String reviewerId;
  final String reviewerName;
  final String reason;
  final String internalNote;
  final int timestamp;

  StoreAuditLog({
    required this.version,
    required this.status,
    required this.reviewerId,
    required this.reviewerName,
    required this.reason,
    this.internalNote = '',
    required this.timestamp,
  });

  factory StoreAuditLog.fromMap(Map<String, dynamic> map) {
    return StoreAuditLog(
      version: (map['version'] as num?)?.toInt() ?? 1,
      status: map['status'] as String? ?? 'pending',
      reviewerId: map['reviewerId'] as String? ?? '',
      reviewerName: map['reviewerName'] as String? ?? '',
      reason: map['reason'] as String? ?? '',
      internalNote: map['internalNote'] as String? ?? '',
      timestamp:
          (map['timestamp'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toMap() => {
    'version': version,
    'status': status,
    'reviewerId': reviewerId,
    'reviewerName': reviewerName,
    'reason': reason,
    'internalNote': internalNote,
    'timestamp': timestamp,
  };
}

/// Model Gian hàng Nông Nghiệp
class StoreModel {
  final String storeId;
  final String ownerId;
  final String ownerName;
  final String
  storeType; // 'individual' (Cá nhân/Nhà vườn) | 'business' (Đơn vị kinh doanh)
  final String?
  businessSubtype; // 'enterprise' (Doanh nghiệp) | 'agent' (Đại lý) | 'coop' (HTX)
  final String storeName;
  final String avatarUrl;
  final String coverUrl;
  final String description;
  final String contactName;
  final String phone;
  final String address;
  final String region;
  final String? pickupLocation;
  final double? latitude;
  final double? longitude;
  final List<String> targetCategories;
  final List<String> fulfillmentMethods;
  final List<String>
  verificationDocs; // Tài liệu xác minh bảo mật (chỉ chủ hồ sơ & admin xem)
  final String? taxCode;
  final String? representative;
  final String
  status; // 'draft' | 'pending' | 'needs_changes' | 'approved' | 'rejected'
  final String? rejectionReason;
  final String operatingStatus; // 'active' | 'suspended' | 'closed'
  final int version; // Phiên bản hồ sơ gửi xét duyệt (tăng mỗi lần resubmit)
  final int? submittedAt;
  final String? reviewedBy;
  final String? reviewedByName;
  final int? reviewedAt;
  final List<StoreAuditLog> auditHistory;
  final int createdAt;
  final int updatedAt;

  StoreModel({
    required this.storeId,
    required this.ownerId,
    this.ownerName = '',
    this.storeType = 'individual',
    this.businessSubtype,
    required this.storeName,
    this.avatarUrl = '',
    this.coverUrl = '',
    this.description = '',
    required this.contactName,
    required this.phone,
    required this.address,
    required this.region,
    this.pickupLocation,
    this.latitude,
    this.longitude,
    this.targetCategories = const [],
    this.fulfillmentMethods = const ['pickup', 'agreed_delivery'],
    this.verificationDocs = const [],
    this.taxCode,
    this.representative,
    this.status = 'draft',
    this.rejectionReason,
    this.operatingStatus = 'active',
    this.version = 1,
    this.submittedAt,
    this.reviewedBy,
    this.reviewedByName,
    this.reviewedAt,
    this.auditHistory = const [],
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isApproved => status == 'approved';
  bool get isActive => operatingStatus == 'active';
  bool get canSell => isApproved && isActive;
  bool get canOwnerChangeOperatingStatus =>
      isApproved && const ['active', 'closed'].contains(operatingStatus);

  factory StoreModel.fromMap(Map<String, dynamic> map, [String? docId]) {
    final ownerIdVal =
        map['ownerId']?.toString() ??
        map['owner_id']?.toString() ??
        map['sellerId']?.toString() ??
        map['userId']?.toString() ??
        '';
    return StoreModel(
      storeId:
          docId ?? map['storeId']?.toString() ?? map['id']?.toString() ?? '',
      ownerId: ownerIdVal,
      ownerName:
          map['ownerName']?.toString() ?? map['owner_name']?.toString() ?? '',
      storeType: map['storeType']?.toString() ?? 'individual',
      businessSubtype: map['businessSubtype']?.toString(),
      storeName:
          map['storeName']?.toString() ??
          map['store_name']?.toString() ??
          map['name']?.toString() ??
          '',
      avatarUrl:
          map['avatarUrl']?.toString() ??
          map['avatar_url']?.toString() ??
          map['avatar']?.toString() ??
          map['logoUrl']?.toString() ??
          '',
      coverUrl:
          map['coverUrl']?.toString() ??
          map['cover_url']?.toString() ??
          map['cover']?.toString() ??
          map['bannerUrl']?.toString() ??
          '',
      description:
          map['description']?.toString() ?? map['desc']?.toString() ?? '',
      contactName:
          map['contactName']?.toString() ??
          map['contact_name']?.toString() ??
          '',
      phone: map['phone']?.toString() ?? map['phone_number']?.toString() ?? '',
      address: map['address']?.toString() ?? '',
      region: map['region']?.toString() ?? map['province']?.toString() ?? '',
      pickupLocation: map['pickupLocation']?.toString(),
      latitude: (map['latitude'] as num?)?.toDouble(),
      longitude: (map['longitude'] as num?)?.toDouble(),
      targetCategories:
          (map['targetCategories'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      fulfillmentMethods:
          (map['fulfillmentMethods'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const ['pickup', 'agreed_delivery'],
      verificationDocs:
          (map['verificationDocs'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      taxCode: map['taxCode']?.toString(),
      representative: map['representative']?.toString(),
      status: map['status']?.toString() ?? 'draft',
      rejectionReason: map['rejectionReason']?.toString(),
      operatingStatus: map['operatingStatus']?.toString() ?? 'active',
      version: (map['version'] as num?)?.toInt() ?? 1,
      submittedAt: (map['submittedAt'] as num?)?.toInt(),
      reviewedBy: map['reviewedBy']?.toString(),
      reviewedByName: map['reviewedByName']?.toString(),
      reviewedAt: (map['reviewedAt'] as num?)?.toInt(),
      auditHistory:
          (map['auditHistory'] as List<dynamic>?)
              ?.where((e) => e is Map)
              .map(
                (e) =>
                    StoreAuditLog.fromMap(Map<String, dynamic>.from(e as Map)),
              )
              .toList() ??
          const [],
      createdAt:
          (map['createdAt'] as num?)?.toInt() ??
          (map['created_at'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
      updatedAt:
          (map['updatedAt'] as num?)?.toInt() ??
          (map['updated_at'] as num?)?.toInt() ??
          DateTime.now().millisecondsSinceEpoch,
    );
  }

  Map<String, dynamic> toRegistrationMap() {
    // Resubmission must not overwrite review or suspension decisions.
    return toMap()..removeWhere(
      (key, _) => const {
        'reviewedBy',
        'reviewedByName',
        'reviewedAt',
        'rejectionReason',
        'auditHistory',
        'operatingStatus',
        'createdAt',
        'verificationDocs',
        'taxCode',
        'representative',
      }.contains(key),
    );
  }

  Map<String, dynamic> toMap() => {
    'storeId': storeId,
    'ownerId': ownerId,
    'ownerName': ownerName,
    'storeType': storeType,
    'businessSubtype': businessSubtype,
    'storeName': storeName,
    'searchPrefixes': TextUtils.searchPrefixes([storeName, region]),
    'avatarUrl': avatarUrl,
    'coverUrl': coverUrl,
    'description': description,
    'contactName': contactName,
    'phone': phone,
    'address': address,
    'region': region,
    'pickupLocation': pickupLocation,
    'latitude': latitude,
    'longitude': longitude,
    'targetCategories': targetCategories,
    'fulfillmentMethods': fulfillmentMethods,
    'verificationDocs': verificationDocs,
    'taxCode': taxCode,
    'representative': representative,
    'status': status,
    'rejectionReason': rejectionReason,
    'operatingStatus': operatingStatus,
    'version': version,
    'submittedAt': submittedAt,
    'reviewedBy': reviewedBy,
    'reviewedByName': reviewedByName,
    'reviewedAt': reviewedAt,
    'auditHistory': auditHistory.map((a) => a.toMap()).toList(),
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}
