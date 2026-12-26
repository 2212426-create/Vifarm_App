import '../../../core/utils/data_value.dart';

/// Model Địa chỉ nhận hàng của người mua
class DeliveryAddressModel {
  final String id;
  final String userId;
  final String recipientName;
  final String phone;
  final String province;
  final String district;
  final String ward;
  final String detailAddress;
  final bool isDefault;
  final double? latitude;
  final double? longitude;
  final int createdAt;
  final int updatedAt;

  DeliveryAddressModel({
    required this.id,
    required this.userId,
    required this.recipientName,
    required this.phone,
    required this.province,
    required this.district,
    required this.ward,
    required this.detailAddress,
    this.isDefault = false,
    this.latitude,
    this.longitude,
    required this.createdAt,
    required this.updatedAt,
  });

  String get fullAddress {
    final parts = [
      detailAddress,
      ward,
      district,
      province,
    ].where((p) => p.trim().isNotEmpty).toList();
    return parts.join(', ');
  }

  factory DeliveryAddressModel.fromMap(
    Map<String, dynamic> map, [
    String? docId,
  ]) {
    return DeliveryAddressModel(
      id: docId ?? map['id'] as String? ?? '',
      userId: map['userId'] as String? ?? '',
      recipientName: map['recipientName'] as String? ?? '',
      phone: map['phone'] as String? ?? '',
      province: map['province'] as String? ?? '',
      district: map['district'] as String? ?? '',
      ward: map['ward'] as String? ?? '',
      detailAddress: map['detailAddress'] as String? ?? '',
      isDefault: map['isDefault'] as bool? ?? false,
      latitude: dataNumber(map['latitude'])?.toDouble(),
      longitude: dataNumber(map['longitude'])?.toDouble(),
      createdAt: dataTimestamp(map['createdAt']),
      updatedAt: dataTimestamp(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() => {
    'id': id,
    'userId': userId,
    'recipientName': recipientName,
    'phone': phone,
    'province': province,
    'district': district,
    'ward': ward,
    'detailAddress': detailAddress,
    'isDefault': isDefault,
    if (latitude != null) 'latitude': latitude,
    if (longitude != null) 'longitude': longitude,
    'createdAt': createdAt,
    'updatedAt': updatedAt,
  };
}
