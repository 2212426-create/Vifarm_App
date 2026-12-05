import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../providers/local_demo_auth_provider.dart';

/// Bottom sheet đăng nhập Local Demo Coordinator (cô lập khỏi Firebase production)
Future<bool?> showLocalDemoLoginSheet(BuildContext context) {
  return showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF1A1B20),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => const _LocalDemoLoginSheet(),
  );
}

class _LocalDemoLoginSheet extends ConsumerStatefulWidget {
  const _LocalDemoLoginSheet();

  @override
  ConsumerState<_LocalDemoLoginSheet> createState() =>
      _LocalDemoLoginSheetState();
}

class _LocalDemoLoginSheetState extends ConsumerState<_LocalDemoLoginSheet> {
  late final TextEditingController _urlController;
  final _usernameController = TextEditingController(text: 'creator_a');
  final _passwordController = TextEditingController(text: 'vf_demo_pass_a');
  bool _submitting = false;
  String? _localError;

  @override
  void initState() {
    super.initState();
    _urlController = TextEditingController(
      text: ref.read(localDemoAuthProvider).baseUrl,
    );
  }

  @override
  void dispose() {
    _urlController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit({
    required String username,
    required String password,
  }) async {
    setState(() {
      _submitting = true;
      _localError = null;
    });
    final ok = await ref.read(localDemoAuthProvider.notifier).signInDemo(
          username: username,
          password: password,
          baseUrl: _urlController.text.trim(),
        );
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _localError = ok ? null : ref.read(localDemoAuthProvider).errorMessage;
    });
    if (ok) {
      Navigator.of(context).pop(true);
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.verified_user_outlined,
                  color: AppTheme.primaryColor,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Đăng nhập Local Demo (VF-AI-004)',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(false),
                  icon: const Icon(Icons.close, color: Colors.white54),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Xác thực trực tiếp qua Copyright Coordinator (SQLite nội bộ, không ghi Firebase production).',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.65),
                fontSize: 12,
                height: 1.4,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _urlController,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Coordinator URL',
                hintText: 'http://10.0.2.2:8010',
                labelStyle: const TextStyle(color: Colors.white70),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Tài khoản demo có sẵn:',
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.8),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () {
                            _usernameController.text = 'creator_a';
                            _passwordController.text = 'vf_demo_pass_a';
                            _submit(
                              username: 'creator_a',
                              password: 'vf_demo_pass_a',
                            );
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.person, size: 16),
                    label: const Text('Creator A'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _submitting
                        ? null
                        : () {
                            _usernameController.text = 'creator_b';
                            _passwordController.text = 'vf_demo_pass_b';
                            _submit(
                              username: 'creator_b',
                              password: 'vf_demo_pass_b',
                            );
                          },
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(color: Colors.white.withValues(alpha: 0.28)),
                      padding: const EdgeInsets.symmetric(vertical: 12),
                    ),
                    icon: const Icon(Icons.person_outline, size: 16),
                    label: const Text('Creator B'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _usernameController,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Username',
                labelStyle: const TextStyle(color: Colors.white70),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _passwordController,
              obscureText: true,
              style: const TextStyle(color: Colors.white, fontSize: 13),
              decoration: InputDecoration(
                labelText: 'Mật khẩu demo',
                labelStyle: const TextStyle(color: Colors.white70),
                filled: true,
                fillColor: Colors.white.withValues(alpha: 0.06),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
            if (_localError != null) ...[
              const SizedBox(height: 10),
              Text(
                _localError!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ],
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: _submitting
                  ? null
                  : () => _submit(
                        username: _usernameController.text.trim(),
                        password: _passwordController.text,
                      ),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryColor,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: _submitting
                  ? const SizedBox(
                      height: 18,
                      width: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Text(
                      'Đăng nhập Local Demo',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
