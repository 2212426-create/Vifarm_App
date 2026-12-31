import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_colors.dart';
import '../../core/media/cloudinary_image.dart';

/// Widget hiển thị hình ảnh an toàn, hỗ trợ validate URL, caching, shimmer loading
/// và fallback placeholder khi URL rỗng, không hợp lệ hoặc lỗi mạng.
class SafeImage extends StatelessWidget {
  final String? imageUrl;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final IconData placeholderIcon;
  final Color? placeholderBackgroundColor;
  final int? memCacheWidth;
  final int? memCacheHeight;

  const SafeImage({
    super.key,
    required this.imageUrl,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.placeholderIcon = Icons.grass,
    this.placeholderBackgroundColor,
    this.memCacheWidth,
    this.memCacheHeight,
  });

  /// Kiểm tra xem URL có hợp lệ và có thể tải qua HTTP/HTTPS hay không
  static bool isValidUrl(String? url) {
    if (url == null || url.trim().isEmpty) return false;
    final trimmed = url.trim();
    final uri = Uri.tryParse(trimmed);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  /// Lấy URL hợp lệ đầu tiên từ danh sách ảnh sản phẩm
  static String? getFirstValidUrl(List<String>? urls) {
    if (urls == null || urls.isEmpty) return null;
    for (final url in urls) {
      if (isValidUrl(url)) return url.trim();
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fallbackBg =
        placeholderBackgroundColor ??
        (isDark ? AppColors.darkSurface : AppColors.primary.withAlpha(20));

    final Widget placeholderWidget = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(color: fallbackBg, borderRadius: borderRadius),
      child: Center(
        child: Icon(
          placeholderIcon,
          size: width != null && width! < 60 ? 24 : 40,
          color: isDark ? AppColors.darkTextHint : AppColors.primary,
        ),
      ),
    );

    if (!isValidUrl(imageUrl)) {
      return placeholderWidget;
    }

    final cleanUrl = cloudinaryImageDelivery(imageUrl!, displayWidth: width);

    Widget imageWidget = CachedNetworkImage(
      imageUrl: cleanUrl,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: memCacheWidth,
      memCacheHeight: memCacheHeight,
      placeholder: (context, url) => Container(
        width: width,
        height: height,
        color: fallbackBg,
        child: const Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      ),
      errorWidget: (context, url, error) => placeholderWidget,
    );

    if (borderRadius != null) {
      return ClipRRect(borderRadius: borderRadius!, child: imageWidget);
    }

    return imageWidget;
  }
}
