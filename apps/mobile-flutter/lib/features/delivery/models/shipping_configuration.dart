import 'shipping_method_model.dart';

/// Seller-entered internal delivery terms; no carrier API or fabricated quote.
class ShippingConfiguration {
  final List<ShippingMethodModel> methods;
  final List<String> provinces;
  final String pickupAddress;
  final String conditions;
  final String preparationTime;
  final int revision;
  ShippingConfiguration({
    required this.methods,
    required this.provinces,
    required this.pickupAddress,
    required this.conditions,
    required this.preparationTime,
    required this.revision,
  });
  static ShippingConfiguration get defaultConfig => ShippingConfiguration(
        methods: ShippingMethodModel.defaultMethods,
        provinces: ['*'],
        pickupAddress: 'Địa chỉ nhà vườn',
        conditions: 'Giao hàng nông sản',
        preparationTime: 'Trong ngày',
        revision: 1,
      );

  factory ShippingConfiguration.fromMap(Map<String, dynamic> map) =>
      ShippingConfiguration(
        methods: (map['methods'] as List? ?? []).map((e) {
          final m = Map<String, dynamic>.from(e as Map);
          final rawFee = m['fee'] ?? m['baseFee'];
          if (rawFee is! num || !rawFee.isFinite || rawFee % 1 != 0)
            throw StateError('Phí vận chuyển phải là số nguyên VND hợp lệ.');
          return ShippingMethodModel(
            id: m['id'] as String,
            name: (m['name'] as String?)?.isNotEmpty == true
                ? m['name'] as String
                : ShippingMethodModel.findById(m['id'] as String?).name,
            description: m['description'] as String? ?? '',
            baseFee: rawFee.toInt(),
            estimatedTime: m['estimatedTime'] as String? ?? '',
          );
        }).toList(),
        provinces: List<String>.from(map['provinces'] as List? ?? []),
        pickupAddress: map['pickupAddress'] as String? ?? '',
        conditions: map['conditions'] as String? ?? '',
        preparationTime: map['preparationTime'] as String? ?? '',
        revision: (map['revision'] as num?)?.toInt() ?? 0,
      )..validate();
  void validate() {
    final ids = methods.map((m) => m.id).toSet();
    if (ids.length != methods.length ||
        methods.any(
          (m) =>
              !ShippingMethodModel.defaultMethods.any((v) => v.id == m.id) ||
              m.baseFee < 0 ||
              m.name.trim().isEmpty,
        ))
      throw StateError('Phương thức hoặc phí không hợp lệ.');
    if (methods.any((m) => m.id == 'farm_pickup') &&
        pickupAddress.trim().isEmpty)
      throw StateError('Cần địa chỉ nhận tại cửa hàng.');
    if (methods.any((m) => m.id != 'farm_pickup') && provinces.isEmpty)
      throw StateError('Cần khu vực giao hàng (hoặc * cho toàn quốc).');
  }

  List<ShippingMethodModel> available(String? province) {
    validate();
    return methods
        .where(
          (m) =>
              m.id == 'farm_pickup' ||
              province != null &&
                  provinces.any(
                    (p) =>
                        p == '*' ||
                        p.trim().toLowerCase() == province.trim().toLowerCase(),
                  ),
        )
        .toList();
  }

  Map<String, dynamic> toMap() => {
    'methods': methods
        .map(
          (m) => {
            'id': m.id,
            'name': m.name,
            'description': m.description,
            'fee': m.baseFee,
            'estimatedTime': m.estimatedTime,
          },
        )
        .toList(),
    'provinces': provinces,
    'pickupAddress': pickupAddress,
    'conditions': conditions,
    'preparationTime': preparationTime,
    'revision': revision,
  };
}
