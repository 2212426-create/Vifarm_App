import 'dart:js_interop';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

/// Only an in-memory blob from the authorized API. Never a public document URL.
class PrivatePdfView extends StatefulWidget {
  const PrivatePdfView({super.key, required this.bytes});
  final Uint8List bytes;
  @override
  State<PrivatePdfView> createState() => _PrivatePdfViewState();
}

class _PrivatePdfViewState extends State<PrivatePdfView> {
  late String _url;
  web.HTMLIFrameElement? _frame;
  String _createUrl() => web.URL.createObjectURL(
    web.Blob(
      [widget.bytes.toJS].toJS,
      web.BlobPropertyBag(type: 'application/pdf'),
    ),
  );
  @override
  void initState() {
    super.initState();
    _url = _createUrl();
  }

  @override
  void didUpdateWidget(covariant PrivatePdfView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.bytes, widget.bytes)) {
      final oldUrl = _url;
      _url = _createUrl();
      _frame?.src = _url;
      web.URL.revokeObjectURL(oldUrl);
    }
  }

  @override
  void dispose() {
    _frame?.src = 'about:blank';
    web.URL.revokeObjectURL(_url);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 420,
    width: double.infinity,
    child: HtmlElementView.fromTagName(
      tagName: 'iframe',
      onElementCreated: (element) {
        final frame = element as web.HTMLIFrameElement;
        if (!mounted) {
          frame.src = 'about:blank';
          return;
        }
        _frame = frame;
        frame.title = 'Tài liệu xác minh riêng tư';
        frame.referrerPolicy = 'no-referrer';
        frame.style
          ..border = '0'
          ..width = '100%'
          ..height = '100%';
        frame.src = _url;
      },
    ),
  );
}
