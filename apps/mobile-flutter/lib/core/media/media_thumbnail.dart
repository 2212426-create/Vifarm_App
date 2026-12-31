import '../services/cloudinary_media_service.dart';

/// Derive a still from the actual public Cloudinary video, never unrelated media.
String cloudinaryVideoThumbnail(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'res.cloudinary.com' ||
      !uri.path.contains('/video/upload/')) {
    return '';
  }
  return CloudinaryMediaUrlBuilder.buildThumbnailUrl(url);
}
