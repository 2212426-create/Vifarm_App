import 'shipping_method_model.dart';
import 'shipping_region.dart';

/// Seller-entered internal delivery terms; no carrier API or fabricated quote.
class ShippingConfiguration {
  final List<ShippingMethodModel> methods;
  final List<String> provinces;
  final String pickupAddress;
  final String conditions;
  final String preparationTime;
  final int revision;
  final int coverageVersion;
  ShippingConfiguration({
    required this.methods,
    required this.provinces,
    required this.pickupAddress,
    required this.conditions,
    required this.preparationTime,
    required this.revision,
    this.coverageVersion = 1,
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
            provinces: m['provinces'] == null
                ? null
                : List<String>.from(m['provinces'] as List),
          );
        }).toList(),
        provinces: List<String>.from(map['provinces'] as List? ?? []),
        pickupAddress: map['pickupAddress'] as String? ?? '',
        conditions: map['conditions'] as String? ?? '',
        preparationTime: map['preparationTime'] as String? ?? '',
        revision: (map['revision'] as num?)?.toInt() ?? 0,
        coverageVersion: map['coverageVersion'] as int? ?? 1,
      )..validate();
  void validate() {
    if (coverageVersion != 1 && coverageVersion != 2) {
      throw StateError('Phiên bản phạm vi vận chuyển chưa được hỗ trợ.');
    }
    final ids = methods.map((m) => m.id).toSet();
    if (methods.isEmpty ||
        ids.length != methods.length ||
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
    if (coverageVersion == 1 && methods.any((m) => m.provinces != null)) {
      throw StateError('Phạm vi riêng cần cấu hình vận chuyển phiên bản 2.');
    }
    if (coverageVersion == 2) {
      // Empty shared scope makes older API versions fail closed for delivery.
      if (provinces.isNotEmpty ||
          methods.any(
            (m) =>
                m.id != 'farm_pickup' &&
                (m.provinces == null ||
                    m.provinces!.isEmpty ||
                    m.provinces!.length > 100 ||
                    m.provinces!.any(
                      (p) => normalizeShippingProvince(p).isEmpty,
                    ) ||
                    (m.id != 'standard' && m.provinces!.contains('*'))),
          )) {
        throw StateError(
          'Nhập khu vực riêng cho từng phương thức; chỉ giao tiêu chuẩn được chọn toàn quốc.',
        );
      }
    }
    if (coverageVersion == 1 &&
        methods.any((m) => m.id != 'farm_pickup') &&
        (provinces.isEmpty || provinces.any((p) => p.trim().isEmpty)))
      throw StateError('Cần khu vực giao hàng (hoặc * cho toàn quốc).');
  }

  List<ShippingMethodModel> available(String? province) {
    validate();
    return methods
        .where(
          (m) =>
              m.id == 'farm_pickup' ||
              (coverageVersion == 2
                  ? shippingRegionMatches(m.provinces ?? [], province)
                  : province != null &&
                        province.trim().isNotEmpty &&
                        provinces.any(
                          (p) =>
                              p == '*' ||
                              p.trim().toLowerCase() ==
                                  province.trim().toLowerCase(),
                        )),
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
            if (coverageVersion == 2 && m.provinces != null)
              'provinces': m.provinces,
          },
        )
        .toList(),
    'provinces': provinces,
    'pickupAddress': pickupAddress,
    'conditions': conditions,
    'preparationTime': preparationTime,
    'revision': revision,
    if (coverageVersion == 2) 'coverageVersion': 2,
  };
}
