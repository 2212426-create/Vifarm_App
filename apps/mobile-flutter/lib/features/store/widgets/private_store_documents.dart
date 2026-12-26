import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../auth/providers/auth_provider.dart';
import '../repositories/store_repository.dart';
import 'private_pdf_view.dart';

final privateStoreRegistrationProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String>((ref, storeId) {
      if (ref.watch(currentUserProvider) == null) {
        throw StateError('Authentication required.');
      }
      return ref.watch(storeRepositoryProvider).privateRegistration(storeId);
    });

/// Authenticated API bytes only: never a public Storage/Cloudinary URL.
class PrivateStoreDocuments extends ConsumerWidget {
  const PrivateStoreDocuments({super.key, required this.storeId});
  final String storeId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ref
      .watch(privateStoreRegistrationProvider(storeId))
      .when(
        loading: () => const LinearProgressIndicator(),
        error: (_, _) => TextButton(
          onPressed: () =>
              ref.invalidate(privateStoreRegistrationProvider(storeId)),
          child: const Text('Không tải được hồ sơ riêng tư. Thử lại'),
        ),
        data: (data) {
          final ids = List<String>.from(data['documentIds'] as List? ?? []);
          final audit = (data['audit'] as List? ?? []).cast<Map>();
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ((data['taxCode'] as String? ?? '').isNotEmpty)
                Text('Mã số thuế / ĐKKD: ${data['taxCode']}'),
              if ((data['representative'] as String? ?? '').isNotEmpty)
                Text('Đại diện: ${data['representative']}'),
              if (ids.isEmpty) const Text('Hồ sơ chưa chọn giấy tờ riêng tư.'),
              for (final id in ids)
                _PrivateDocument(
                  key: ValueKey('$storeId/$id'),
                  storeId: storeId,
                  documentId: id,
                ),
              for (final entry in audit)
                ListTile(
                  title: Text('v${entry['version']} • ${entry['action']}'),
                  subtitle: Text(
                    '${entry['reason'] ?? ''}\n${entry['internalNote'] ?? ''}',
                  ),
                ),
            ],
          );
        },
      );
}

class _PrivateDocument extends ConsumerStatefulWidget {
  const _PrivateDocument({
    super.key,
    required this.storeId,
    required this.documentId,
  });
  final String storeId, documentId;
  @override
  ConsumerState<_PrivateDocument> createState() => _PrivateDocumentState();
}

class _PrivateDocumentState extends ConsumerState<_PrivateDocument> {
  Future<Map<String, dynamic>>? request;
  String? requestUid;
  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(currentUserProvider)?.uid;
    if (requestUid != uid) {
      request = null;
      requestUid = null;
    }
    if (uid == null) return const SizedBox.shrink();
    return Column(
      children: [
        TextButton(
          onPressed: () => setState(() {
            requestUid = uid;
            request = ref
                .read(storeRepositoryProvider)
                .privateDocument(widget.storeId, widget.documentId);
            // Subscribe immediately: a fast API error can precede the frame
            // where FutureBuilder subscribes. The original future still
            // reaches FutureBuilder's visible error/retry state.
            request!.ignore();
          }),
          child: const Text('Xem giấy tờ xác minh'),
        ),
        if (request != null && requestUid == uid)
          FutureBuilder<Map<String, dynamic>>(
            key: ValueKey(uid),
            future: request,
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return const Text('Không đọc được tài liệu. Thử lại.');
              }
              if (!snapshot.hasData) return const LinearProgressIndicator();
              final data = snapshot.data!;
              return Column(
                children: [
                  if (data['mimeType'] == 'application/pdf')
                    PrivatePdfView(
                      key: ValueKey('$uid/${widget.documentId}'),
                      bytes: base64Decode(data['contentBase64'] as String),
                    )
                  else
                    Image.memory(
                      base64Decode(data['contentBase64'] as String),
                      height: 240,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) =>
                          const Text('Tài liệu ảnh không đọc được.'),
                    ),
                  TextButton(
                    onPressed: () => setState(() {
                      request = null;
                      requestUid = null;
                    }),
                    child: const Text('Đóng tài liệu'),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}
