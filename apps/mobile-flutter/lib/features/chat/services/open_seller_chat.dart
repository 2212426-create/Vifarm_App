import 'package:toptop_flutter/core/router/auth_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../auth/providers/auth_provider.dart';
import '../../profile/providers/profile_provider.dart';

/// A store ID is never a fallback for a missing account UID.
Future<void> openSellerChat(
  BuildContext context,
  WidgetRef ref, {
  required String ownerUid,
  required String storeName,
  String avatarUrl = '',
}) async {
  final current = ref.read(currentUserProvider);
  if (current == null) {
    requestAuthentication(context);
    return;
  }
  try {
    if (ownerUid.trim().isEmpty || ownerUid == current.uid) {
      throw StateError(
        ownerUid == current.uid
            ? 'Bạn đang xem gian hàng của chính mình.'
            : 'Gian hàng chưa có tài khoản nhận tin hợp lệ.',
      );
    }
    final profile = await ref
        .read(profileRepositoryProvider)
        .getProfile(ownerUid);
    if (profile == null) {
      throw StateError('Tài khoản nhận tin của gian hàng không còn tồn tại.');
    }
    if (!context.mounted) return;
    context.push(
      Uri(
        path: '/chat/$ownerUid',
        queryParameters: {
          'name': storeName,
          'avatar': avatarUrl.isNotEmpty ? avatarUrl : profile.avatarUrl,
        },
      ).toString(),
    );
  } catch (error) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          error is StateError
              ? error.message.toString()
              : 'Không xác minh được người nhận. Vui lòng thử lại.',
        ),
      ),
    );
  }
}
