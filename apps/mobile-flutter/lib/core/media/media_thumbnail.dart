/// Derive a still from the actual public Cloudinary video, never unrelated media.
String cloudinaryVideoThumbnail(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'res.cloudinary.com' ||
      !uri.path.contains('/video/upload/')) {
    return '';
  }
  final path = uri.path
      .replaceFirst('/video/upload/', '/video/upload/so_0,f_jpg/')
      .replaceFirst(RegExp(r'\.[^/.]+$'), '.jpg');
  return uri.replace(path: path).toString();
}
