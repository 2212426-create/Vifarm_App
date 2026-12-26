import '../../../core/media/cloudinary_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/commerce_quantity.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/quote_model.dart';
import '../repositories/quote_repository.dart';

/// Parses an explicitly entered seller shipping fee. Empty text is invalid;
/// zero is accepted only when the seller typed it deliberately.
int? parseSellerShippingFee(String raw) {
  final value = int.tryParse(raw.trim());
  return value == null || value < 0 ? null : value;
}

/// Structured Card hiển thị Yêu cầu báo giá & Thỏa thuận giá
class QuoteCardWidget extends ConsumerStatefulWidget {
  final QuoteRequestModel quote;

  const QuoteCardWidget({super.key, required this.quote});

  @override
  ConsumerState<QuoteCardWidget> createState() => _QuoteCardWidgetState();
}

class _QuoteCardWidgetState extends ConsumerState<QuoteCardWidget> {
  final _priceController = TextEditingController();
  // Shipping is part of the seller's explicit offer. Do not pre-fill a fee
  // that could be mistaken for the store's configured shipping terms.
  final _shippingController = TextEditingController();
  final _notesController = TextEditingController();

  final _addressController = TextEditingController();
  final _phoneController = TextEditingController();

  bool _isSubmitting = false;

  Future<void> _rejectQuote(BuildContext context) async {
    if (_isSubmitting) return;
    setState(() => _isSubmitting = true);
    try {
      await ref
          .read(quoteRepositoryProvider)
          .rejectQuote(
            quoteId: widget.quote.id,
            expectedVersion: widget.quote.currentVersion,
            expectedStatus: widget.quote.status,
          );
    } catch (error) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is StateError
                  ? error.message.toString()
                  : 'Không thể từ chối báo giá.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  @override
  void dispose() {
    _priceController.dispose();
    _shippingController.dispose();
    _notesController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  void _showSellerQuoteModal(BuildContext context) {
    final openedQuote = widget.quote;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Báo Giá / Thỏa Thuận (Phiên bản ${openedQuote.currentVersion + 1})',
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Sản phẩm: ${openedQuote.productName} x ${openedQuote.quantity} ${openedQuote.unit}',
                ),
                const SizedBox(height: 12),

                TextField(
                  controller: _priceController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Giá đơn vị sản phẩm (VND) *',
                    hintText: 'VD: 80000',
                  ),
                ),
                const SizedBox(height: 10),

                TextField(
                  controller: _shippingController,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Phí vận chuyển ước tính (VND) *',
                    hintText: 'VD: 35000',
                  ),
                ),
                const SizedBox(height: 10),

                TextField(
                  controller: _notesController,
                  decoration: const InputDecoration(
                    labelText: 'Ghi chú cho người mua',
                    hintText: 'Đóng thùng gỗ / Giao hỏa tốc...',
                  ),
                ),
                const SizedBox(height: 16),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _isSubmitting
                        ? null
                        : () async {
                            if (_isSubmitting) return;
                            final itemPrice =
                                int.tryParse(_priceController.text.trim()) ?? 0;
                            final shipFee = parseSellerShippingFee(
                              _shippingController.text,
                            );
                            if (itemPrice <= 0 ||
                                shipFee == null ||
                                shipFee < 0) {
                              ScaffoldMessenger.of(ctx).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Vui lòng nhập giá sản phẩm và phí vận chuyển hợp lệ.',
                                  ),
                                ),
                              );
                              return;
                            }

                            setSheetState(() => _isSubmitting = true);
                            try {
                              await ref
                                  .read(quoteRepositoryProvider)
                                  .submitQuoteOffer(
                                    quoteId: openedQuote.id,
                                    expectedVersion: openedQuote.currentVersion,
                                    itemPrice: itemPrice,
                                    shippingFee: shipFee,
                                    validHours: 48,
                                    notes: _notesController.text.trim(),
                                  );
                              if (ctx.mounted) Navigator.pop(ctx);
                            } catch (error) {
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      error is StateError
                                          ? error.message.toString()
                                          : 'Chưa gửi được báo giá. Vui lòng thử lại.',
                                    ),
                                  ),
                                );
                              }
                            } finally {
                              if (ctx.mounted) {
                                setSheetState(() => _isSubmitting = false);
                              } else if (mounted) {
                                setState(() => _isSubmitting = false);
                              }
                            }
                          },
                    child: const Text('Gửi Báo Giá Mới'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _showBuyerConfirmModal(BuildContext context) {
    final openedQuote = widget.quote;
    final reviewedVersion = openedQuote.latestVersion;
    if (reviewedVersion == null) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          return SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 16,
              right: 16,
              top: 16,
              bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Xác Nhận Báo Giá & Đặt Hàng',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
                const SizedBox(height: 12),
                Text('Phiên bản ${reviewedVersion.version}'),
                Text(
                  '${openedQuote.productName}: ${commerceQuantity(openedQuote.quantity)} ${openedQuote.unit}',
                ),
                Text(
                  'Phí vận chuyển: ${_formatVND(reviewedVersion.shippingFee)}',
                ),
                Text(
                  'Tổng thanh toán: ${_formatVND(reviewedVersion.grandTotal)}',
                ),
                const SizedBox(height: 12),

                TextField(
                  controller: _phoneController,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Số điện thoại nhận hàng *',
                    hintText: 'VD: 0987654321',
                  ),
                ),
                const SizedBox(height: 10),

                TextField(
                  controller: _addressController,
                  decoration: const InputDecoration(
                    labelText: 'Địa chỉ nhận hàng chi tiết *',
                    hintText: 'VD: Số 12, Thôn 2, Xã Hiệp An, Đức Trọng',
                  ),
                ),
                const SizedBox(height: 16),

                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    onPressed: _isSubmitting
                        ? null
                        : () async {
                            if (_isSubmitting) return;
                            if (_addressController.text.trim().isEmpty ||
                                _phoneController.text.trim().isEmpty) {
                              return;
                            }

                            setSheetState(() => _isSubmitting = true);
                            try {
                              final orderId = await ref
                                  .read(quoteRepositoryProvider)
                                  .acceptQuoteOffer(
                                    quoteId: openedQuote.id,
                                    expectedVersion: reviewedVersion.version,
                                    deliveryAddress: _addressController.text
                                        .trim(),
                                    contactPhone: _phoneController.text.trim(),
                                  );
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Đã tạo đơn hàng từ báo giá thành công!',
                                    ),
                                  ),
                                );
                                context.push('/orders/$orderId');
                              }
                            } catch (e) {
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('Lỗi: $e')),
                                );
                              }
                            } finally {
                              if (ctx.mounted) {
                                setSheetState(() => _isSubmitting = false);
                              } else if (mounted) {
                                setState(() => _isSubmitting = false);
                              }
                            }
                          },
                    child: const Text('Chốt Đơn Hàng Ngay'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentUser = ref.watch(currentUserProvider);
    final isBuyer = currentUser?.uid == widget.quote.buyerId;
    final isSeller = currentUser?.uid == widget.quote.sellerId;
    final version = widget.quote.latestVersion;

    return Card(
      elevation: 2,
      margin: const EdgeInsets.symmetric(vertical: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'Thỏa thuận báo giá (v${widget.quote.currentVersion})',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                _buildStatusBadge(widget.quote.status, widget.quote.isExpired),
              ],
            ),
            const Divider(),

            // Product summary
            Row(
              children: [
                Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    color: AppColors.primary.withAlpha(20),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: widget.quote.productImage.isNotEmpty
                      ? Image.network(
                          cloudinaryImageDelivery(
                            widget.quote.productImage,
                            displayWidth: 80,
                          ),
                          fit: BoxFit.cover,
                          errorBuilder: (ctx, err, st) =>
                              const Icon(Icons.image, color: Colors.grey),
                        )
                      : const Icon(Icons.grass, color: AppColors.primary),
                ),
                const SizedBox(width: 10),

                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.quote.productName,
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                        ),
                      ),
                      Text(
                        'Số lượng đặt mua: ${widget.quote.quantity} ${widget.quote.unit}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // Price Details if quoted
            if (version != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: AppColors.primary.withAlpha(15),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Giá đơn vị:'),
                        Text(
                          '${_formatVND(version.itemPrice)} / ${widget.quote.unit}',
                        ),
                      ],
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Phí giao hàng:'),
                        Text(_formatVND(version.shippingFee)),
                      ],
                    ),
                    const Divider(),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Tổng thanh toán:',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        Text(
                          _formatVND(version.grandTotal),
                          style: const TextStyle(
                            fontWeight: FontWeight.bold,
                            color: AppColors.primary,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                    if (version.notes.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Ghi chú: ${version.notes}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Colors.grey,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],

            const SizedBox(height: 12),

            // Action Buttons
            Row(
              children: [
                if (isSeller &&
                    ['pending', 'quoted'].contains(widget.quote.status)) ...[
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: _isSubmitting
                          ? null
                          : () => _showSellerQuoteModal(context),
                      child: Text(
                        widget.quote.status == 'pending'
                            ? 'Báo Giá Ngay'
                            : 'Gửi Báo Giá Mới',
                      ),
                    ),
                  ),
                  if (widget.quote.status == 'pending' ||
                      widget.quote.status == 'quoted') ...[
                    const SizedBox(width: 8),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                      ),
                      onPressed: _isSubmitting
                          ? null
                          : () => _rejectQuote(context),
                      child: const Text('Từ chối'),
                    ),
                  ],
                ],

                if (isBuyer &&
                    widget.quote.status == 'quoted' &&
                    !widget.quote.isExpired) ...[
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primary,
                      ),
                      onPressed: _isSubmitting
                          ? null
                          : () => _showBuyerConfirmModal(context),
                      child: const Text(
                        'Xác Nhận & Đặt Hàng',
                        style: TextStyle(color: Colors.white),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    onPressed: _isSubmitting
                        ? null
                        : () => _rejectQuote(context),
                    child: const Text('Từ chối'),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBadge(String status, bool isExpired) {
    if (isExpired && status != 'accepted') {
      return const Chip(
        label: Text(
          'Hết hạn',
          style: TextStyle(color: Colors.white, fontSize: 10),
        ),
        backgroundColor: Colors.grey,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
      );
    }

    switch (status) {
      case 'pending':
        return const Chip(
          label: Text(
            'Chờ báo giá',
            style: TextStyle(color: Colors.white, fontSize: 10),
          ),
          backgroundColor: AppColors.warning,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
      case 'quoted':
        return const Chip(
          label: Text(
            'Đã báo giá',
            style: TextStyle(color: Colors.white, fontSize: 10),
          ),
          backgroundColor: AppColors.primary,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
      case 'accepted':
        return const Chip(
          label: Text(
            'Đã chốt đơn',
            style: TextStyle(color: Colors.white, fontSize: 10),
          ),
          backgroundColor: AppColors.success,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        );
      default:
        return Chip(
          label: Text(
            const {
                  'rejected': 'Đã từ chối',
                  'cancelled': 'Đã hủy',
                  'expired': 'Hết hạn',
                }[status] ??
                'Đang cập nhật',
            style: const TextStyle(color: Colors.white, fontSize: 10),
          ),
          backgroundColor: Colors.grey,
        );
    }
  }

  String _formatVND(int price) {
    if (price <= 0) return '0đ';
    return '${price.toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => '.')}đ';
  }
}
