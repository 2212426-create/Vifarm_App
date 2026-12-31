import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../providers/auth_provider.dart';
import '../models/session_model.dart';

class SessionScreen extends ConsumerWidget {
  const SessionScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    void retry() {
      final uid = ref.read(authStateProvider).valueOrNull?.uid;
      if (uid == null) return;
      try {
        ref.read(authRepositoryProvider).retryBootstrap(uid);
      } on SessionException catch (error) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(sessionErrorMessage(error))),
        );
        return;
      }
      ref.invalidate(sessionProvider);
    }
    return Scaffold(
      appBar: AppBar(
        title: const Text('Phiên sử dụng'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/home'),
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (session.isLoading) ...[
                const CircularProgressIndicator(),
                const SizedBox(height: 16),
                const Text('Đang xác minh phiên sử dụng…'),
                TextButton(onPressed: retry, child: const Text('Thử lại')),
              ]
              else ...[
                Text(
                  session.hasError
                      ? sessionErrorMessage(session.error!)
                      : 'Vui lòng đăng nhập.',
                ),
                TextButton(
                  onPressed: retry,
                  child: const Text('Thử lại'),
                ),
                if (session.error is SessionException &&
                    (session.error as SessionException).code ==
                        'profile-required')
                  TextButton(
                    onPressed: () async {
                      final user = ref.read(authStateProvider).valueOrNull;
                      if (user == null) return;
                      try {
                        await ref
                            .read(authRepositoryProvider)
                            .bootstrap(user, initialize: true);
                        ref.invalidate(sessionProvider);
                      } catch (e) {
                        if (context.mounted)
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(sessionErrorMessage(e))),
                          );
                      }
                    },
                    child: const Text('Hoàn tất hồ sơ'),
                  ),
                TextButton(
                  onPressed: () =>
                      ref.read(authNotifierProvider.notifier).signOut(),
                  child: const Text('Đăng xuất'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
