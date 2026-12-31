from pathlib import Path
r=Path(__file__).resolve().parents[1]
p=r/'apps/mobile-flutter/lib/features/products/layouts/edit_product_screen.dart';s=p.read_text(encoding='utf8')
needle='                  controller: _descriptionController,'
a=s.index('                TextFormField(',s.index('  Widget build')) if False else s.rfind('                TextFormField(',0,s.index(needle))
if a<0:raise RuntimeError('Description field boundary not found')
s=s[:a]+'''                TextFormField(controller: _originController, maxLength: 2000, decoration: const InputDecoration(labelText: 'Nguồn gốc (tự khai, không bắt buộc)')),
                const SizedBox(height: 12),
                TextFormField(controller: _qualityController, maxLength: 2000, decoration: const InputDecoration(labelText: 'Chất lượng / phương pháp canh tác (tự khai)')),
                const Text('Thông tin tự khai không thay thế chứng nhận hoặc xác minh chất lượng.'),
                const SizedBox(height: 12),
'''+s[a:]
p.write_text(s,encoding='utf8')
