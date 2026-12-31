import 'dart:typed_data';
import 'package:flutter/material.dart';

class PrivatePdfView extends StatelessWidget {
  const PrivatePdfView({super.key, required this.bytes});
  final Uint8List bytes;
  @override
  Widget build(BuildContext context) =>
      const Text('Vui lòng dùng Chrome để xem tài liệu PDF riêng tư.');
}
