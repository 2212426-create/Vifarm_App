import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import '../../core/media/cloudinary_image.dart';

/// Avatar with an initials fallback when a legacy/Cloudinary URL is unavailable.
class SafeAvatar extends StatelessWidget {
  const SafeAvatar({
    super.key,
    this.imageUrl,
    this.name,
    this.radius = 20,
    this.backgroundColor,
  });

  final String? imageUrl;
  final String? name;
  final double radius;
  final Color? backgroundColor;

  String get _initials {
    final value = (name ?? '').trim();
    if (value.isEmpty) return '?';
    final parts = value
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    return parts.take(2).map((p) => p.substring(0, 1)).join().toUpperCase();
  }

  Widget _fallback(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor:
        backgroundColor ?? Theme.of(context).colorScheme.primaryContainer,
    child: Text(
      _initials,
      style: TextStyle(fontWeight: FontWeight.w700, fontSize: radius * .65),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final url = imageUrl?.trim() ?? '';
    if (url.isEmpty) return _fallback(context);
    return ClipOval(
      child: SizedBox(
        width: radius * 2,
        height: radius * 2,
        child: CachedNetworkImage(
          imageUrl: cloudinaryImageDelivery(url, displayWidth: radius * 2),
          fit: BoxFit.cover,
          errorWidget: (_, _, _) => _fallback(context),
          placeholder: (_, _) => _fallback(context),
        ),
      ),
    );
  }
}
