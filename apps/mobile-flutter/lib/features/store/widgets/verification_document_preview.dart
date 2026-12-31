import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Local preview only. Remote documents still require the private viewer.
class VerificationDocumentPreview extends StatelessWidget {
  const VerificationDocumentPreview({
    super.key,
    required this.file,
    required this.fileName,
  });

  final XFile? file;
  final String? fileName;

  @override
  Widget build(BuildContext context) {
    if (file == null) return const Icon(Icons.verified_user_outlined);
    if ((fileName ?? file!.name).toLowerCase().endsWith('.pdf')) {
      return const Icon(Icons.picture_as_pdf_outlined, semanticLabel: 'PDF');
    }
    Widget failed(BuildContext context, Object error, StackTrace? stack) =>
        const Icon(Icons.broken_image_outlined);
    return kIsWeb
        ? Image.network(file!.path, fit: BoxFit.cover, errorBuilder: failed)
        : Image.file(File(file!.path), fit: BoxFit.cover, errorBuilder: failed);
  }
}
