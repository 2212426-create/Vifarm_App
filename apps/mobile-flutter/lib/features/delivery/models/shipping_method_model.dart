/// Phương thức giao hàng nông sản
class ShippingMethodModel {
  final String
  id; // 'standard' | 'local_express' | 'seller_delivery' | 'farm_pickup'
  final String name;
  final String description;
  final int baseFee; // VND
  final String estimatedTime;

  /// V2 only. Null inherits the legacy shared list; [] never means nationwide.
  final List<String>? provinces;

  const ShippingMethodModel({
    required this.id,
    required this.name,
    required this.description,
    required this.baseFee,
    required this.estimatedTime,
    this.provinces,
  });

  static const List<ShippingMethodModel> defaultMethods = [
    ShippingMethodModel(
      id: 'standard',
      name: 'Giao hàng tiêu chuẩn',
      description: 'Phù hợp hàng hóa thông thường (2-3 ngày)',
      baseFee: 30000,
      estimatedTime: '2-3 ngày',
    ),
    ShippingMethodModel(
      id: 'local_express',
      name: 'Giao nhanh nội vùng',
      description: 'Dành cho nông sản tươi, giao trong ngày',
      baseFee: 25000,
      estimatedTime: 'Trong ngày (4-8h)',
    ),
    ShippingMethodModel(
      id: 'seller_delivery',
      name: 'Nhà vườn tự giao',
      description: 'Nhà vườn trực tiếp vận chuyển bằng xe chuyên dụng',
      baseFee: 20000,
      estimatedTime: 'Theo thỏa thuận',
    ),
    ShippingMethodModel(
      id: 'farm_pickup',
      name: 'Nhận trực tiếp tại nhà vườn',
      description: 'Người mua đến nhận hàng trực tiếp tại trang trại',
      baseFee: 0,
      estimatedTime: 'Hẹn giờ nhận',
    ),
  ];

  static ShippingMethodModel findById(String? id) {
    return defaultMethods.firstWhere(
      (m) => m.id == id,
      orElse: () => defaultMethods.first,
    );
  }
}
