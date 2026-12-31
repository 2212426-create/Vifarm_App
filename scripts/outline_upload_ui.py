from pathlib import Path
r=Path(__file__).resolve().parents[1]
p=r/'apps/mobile-flutter/lib/features/video_upload/layouts/video_description_screen.dart';s=p.read_text(encoding='utf8')
s=s.replace("import 'package:google_generative_ai/google_generative_ai.dart';\n",'').replace("import '../../../core/constants/app_constants.dart';\n",'')
s="import '../../products/models/product_model.dart';\nimport '../services/gemini_service.dart';\n"+s
a=s.index('  Future<void> _suggestHashtags() async {');b=s.index('  Future<void> _handleUpdate()',a)
s=s[:a]+'''  Future<void> _suggestHashtags() async {
    if (_isAiLoading) return;
    setState(() => _isAiLoading = true);
    try {
      final gemini = ref.read(geminiServiceProvider);
      SemanticVideoAnalysis analysis;
      if (widget.videoFile != null) {
        analysis = await gemini.analyzeVideo(widget.videoFile!, description: _descController.text.trim());
      } else if (_isEditMode && _previewUrl.isNotEmpty) {
        final response = await http.get(Uri.parse(_previewUrl)).timeout(const Duration(seconds: 8));
        if (response.statusCode != 200) throw StateError('Không thể tải ảnh bìa để gợi ý.');
        analysis = await gemini.analyze(response.bodyBytes, 'image/jpeg', description: _descController.text.trim());
      } else {
        throw StateError('Chọn video trước khi yêu cầu phân tích. Bạn có thể nhập hashtag thủ công.');
      }
      if (!mounted) return;
      final selected = analysis.hashtags.toSet();
      final confirmed = await showDialog<bool>(context: context, builder: (dialogContext) => StatefulBuilder(builder: (context, change) => AlertDialog(
        title: Text(analysis.source == 'video' ? 'Gợi ý từ video đã chọn' : 'Gợi ý từ ảnh bìa'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(analysis.summary), const SizedBox(height: 12),
          Wrap(spacing: 6, children: analysis.hashtags.map((tag) => FilterChip(label: Text(tag), selected: selected.contains(tag), onSelected: (value) => change(() { value ? selected.add(tag) : selected.remove(tag); }))).toList()),
          const SizedBox(height: 8), const Text('Gợi ý ngữ nghĩa, không phải kết luận bản quyền.'),
        ])), actions: [TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Bỏ qua')), FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Dùng hashtag đã chọn'))],
      )));
      if (confirmed == true && mounted && selected.isNotEmpty) {
        _descController.text = '${_descController.text.trim()} ${selected.join(' ')}'.trim();
        _descController.selection = TextSelection.collapsed(offset: _descController.text.length);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e is StateError ? e.message.toString() : 'Chưa thể gợi ý AI. Hãy nhập hashtag thủ công.')));
    } finally { if (mounted) setState(() => _isAiLoading = false); }
  }

  Future<void> _pickProducts(StoreModel store) async {
    final selected = _productIdController.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toSet();
    final future = ref.read(firestoreProvider).collection('products').where('sellerId', isEqualTo: store.ownerId)
      .where('status', isEqualTo: 'active').where('moderationStatus', isEqualTo: 'approved').limit(50).get();
    final confirmed = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (sheet) => StatefulBuilder(builder: (context, change) => SafeArea(child: SizedBox(height: MediaQuery.sizeOf(context).height * .75, child: Column(children: [
      const Padding(padding: EdgeInsets.all(16), child: Text('Chọn sản phẩm từ gian hàng của bạn (tối đa 5)')),
      Expanded(child: FutureBuilder(future: future, builder: (context, snapshot) {
        if (snapshot.hasError) return const Center(child: Text('Không thể tải sản phẩm. Vui lòng thử lại.'));
        if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
        final products = snapshot.data!.docs.map((d) => ProductModel.fromMap(d.data(), d.id)).where((p) => p.storeId == store.storeId).toList();
        if (products.isEmpty) return const Center(child: Text('Chưa có sản phẩm đang bán đã được duyệt.'));
        return ListView(children: products.map((product) => CheckboxListTile(
          value: selected.contains(product.id), secondary: product.images.isEmpty ? const Icon(Icons.shopping_basket) : CachedNetworkImage(imageUrl: product.images.first, width: 48, height: 48, fit: BoxFit.cover),
          title: Text(product.name), subtitle: Text(product.saleType == 'quote_required' ? 'Liên hệ báo giá' : '${product.listedPrice} đ/${product.unit}'),
          onChanged: (value) => change(() { if (value == true && selected.length < 5) { selected.add(product.id); } else if (value == false) { selected.remove(product.id); } }),
        )).toList());
      })),
      FilledButton(onPressed: () => Navigator.pop(sheet, true), child: const Text('Gắn sản phẩm đã chọn')),
    ])))));
    if (confirmed == true && mounted) setState(() => _productIdController.text = selected.join(','));
  }

'''+s[b:]
# Remove forbidden public projection writes after canonical metadata succeeds.
a=s.index('      await firestore\n          .collection(\'video_summaries\')',s.index('  Future<void> _handleUpdate'))
b=s.index('      if (mounted)',a);s=s[:a]+s[b:]
s=s.replace("        'description': description,", "        'description': description,\n        'taggedProductIds': _productIdController.text.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),",1)
s=s.replace("        _selectedTopic = data['topic'] as String?;", "        _selectedTopic = data['topic'] as String?;\n        _productIdController.text = (data['taggedProductIds'] as List? ?? []).join(',');")
a=s.index('              TextField(\n                controller: _productIdController,');b=s.index('            ] else ...[',a)
s=s[:a]+'''              OutlinedButton.icon(
                onPressed: () => _pickProducts(userStoreAsync.valueOrNull!), icon: const Icon(Icons.add_shopping_cart),
                label: Text(_productIdController.text.isEmpty ? 'Chọn sản phẩm của gian hàng' : 'Đã chọn ${_productIdController.text.split(',').length} sản phẩm — thay đổi'),
              ),
'''+s[b:]
p.write_text(s,encoding='utf8')
