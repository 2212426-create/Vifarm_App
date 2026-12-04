import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/providers/local_demo_auth_provider.dart';
import '../../auth/widgets/local_demo_login_sheet.dart';
import '../services/copyright_coordinator_service.dart';

/// Màn hình theo dõi trạng thái phân tích bản quyền & kiểm duyệt của Creator (WP2)
class MyCopyrightVideosScreen extends ConsumerStatefulWidget {
  const MyCopyrightVideosScreen({super.key});

  @override
  ConsumerState<MyCopyrightVideosScreen> createState() =>
      _MyCopyrightVideosScreenState();
}

class _MyCopyrightVideosScreenState
    extends ConsumerState<MyCopyrightVideosScreen> {
  List<CoordinatorVideoStatus> _videos = const [];
  bool _loading = true;
  String? _error;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _refresh(silent: false));
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _scheduleAutoPollIfNeeded(List<CoordinatorVideoStatus> items) {
    _pollTimer?.cancel();
    final hasInFlight = items.any((v) => !v.isTerminal);
    if (hasInFlight && mounted) {
      _pollTimer = Timer(const Duration(seconds: 2), () {
        if (mounted) _refresh(silent: true);
      });
    }
  }

  Future<void> _refresh({bool silent = false}) async {
    final demoAuth = ref.read(localDemoAuthProvider);
    if (!demoAuth.isLoggedIn) {
      if (mounted) {
        setState(() {
          _loading = false;
          _videos = const [];
          _error =
              'Vui lòng đăng nhập tài khoản Local Demo để xem danh sách video và trạng thái phân tích.';
        });
      }
      return;
    }

    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }

    try {
      final service = ref.read(copyrightCoordinatorProvider);
      final items = await service.getMyVideos(token: demoAuth.token!);
      if (!mounted) return;
      setState(() {
        _videos = items;
        _loading = false;
        _error = null;
      });
      _scheduleAutoPollIfNeeded(items);
    } on CoordinatorApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error =
            'Không thể kết nối Copyright Coordinator (${demoAuth.baseUrl}).';
      });
    }
  }

  Color _statusColor(CoordinatorVideoStatus v) {
    if (v.moderationStatus == 'approved' && v.isPublic) {
      return Colors.greenAccent;
    }
    if (v.moderationStatus == 'rejected' || v.isWorkerError) {
      return Colors.redAccent;
    }
    if (v.hasSimilarityMatch) {
      return Colors.amber;
    }
    if (v.isWaitingHumanReview) {
      return Colors.lightBlueAccent;
    }
    return AppTheme.primaryColor;
  }

  String _protectionLabel(CoordinatorVideoStatus v) {
    switch (v.copyrightProtectionStatus) {
      case 'protected':
        return 'Bảo vệ bản quyền động: Đã kích hoạt';
      case 'pending_approval':
      case 'pending_protection':
        return 'Bảo vệ bản quyền động: Chờ Admin xác nhận';
      case 'rejected':
      case 'denied':
        return 'Bảo vệ bản quyền động: Không được cấp';
      case 'revoked':
        return 'Bảo vệ bản quyền động: Đã thu hồi';
      default:
        return v.copyrightProtectionRequested
            ? 'Đã yêu cầu bảo vệ bản quyền'
            : 'Không đăng ký bảo vệ bản quyền';
    }
  }

  @override
  Widget build(BuildContext context) {
    final demoAuth = ref.watch(localDemoAuthProvider);

    return Scaffold(
      backgroundColor: AppTheme.backgroundColor,
      appBar: AppBar(
        backgroundColor: AppTheme.backgroundColor,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          onPressed: () {
            if (context.canPop()) {
              context.pop();
            } else {
              context.go('/home');
            }
          },
        ),
        title: const Text(
          'Video của tôi & Bản quyền',
          style: TextStyle(color: Colors.white, fontSize: 16),
        ),
        actions: [
          IconButton(
            tooltip: 'Đổi tài khoản Local Demo',
            icon: const Icon(Icons.switch_account, color: Colors.white70),
            onPressed: () async {
              final changed = await showLocalDemoLoginSheet(context);
              if (changed == true && mounted) {
                _refresh(silent: false);
              }
            },
          ),
          IconButton(
            tooltip: 'Làm mới',
            icon: const Icon(Icons.refresh, color: Colors.white),
            onPressed: () => _refresh(silent: false),
          ),
        ],
      ),
      body: Column(
        children: [
          if (demoAuth.isLoggedIn)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.05),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white12),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.verified_user,
                    color: AppTheme.primaryColor,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${demoAuth.user!.displayName} (@${demoAuth.user!.username})',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                        Text(
                          'Coordinator: ${demoAuth.baseUrl}',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.push('/camera'),
                    child: const Text('Đăng mới'),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(
                    child: CircularProgressIndicator(
                      color: AppTheme.primaryColor,
                    ),
                  )
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.cloud_off,
                                color: Colors.white54,
                                size: 48,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 14,
                                ),
                              ),
                              const SizedBox(height: 16),
                              ElevatedButton(
                                onPressed: () => demoAuth.isLoggedIn
                                    ? _refresh(silent: false)
                                    : showLocalDemoLoginSheet(context),
                                child: Text(
                                  demoAuth.isLoggedIn
                                      ? 'Thử lại'
                                      : 'Đăng nhập Local Demo',
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : _videos.isEmpty
                        ? Center(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.video_library_outlined,
                                  color: Colors.white38,
                                  size: 54,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Tài khoản này chưa đăng video nào.',
                                  style: TextStyle(color: Colors.white60),
                                ),
                                const SizedBox(height: 12),
                                ElevatedButton.icon(
                                  onPressed: () => context.push('/camera'),
                                  icon: const Icon(Icons.add),
                                  label: const Text('Tải video lên để kiểm tra'),
                                ),
                              ],
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: () => _refresh(silent: false),
                            child: ListView.separated(
                              padding: const EdgeInsets.all(16),
                              itemCount: _videos.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                final v = _videos[index];
                                final color = _statusColor(v);
                                return Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF1A1B20),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: color.withValues(alpha: 0.45),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              v.title.isNotEmpty
                                                  ? v.title
                                                  : v.videoId,
                                              style: const TextStyle(
                                                color: Colors.white,
                                                fontWeight: FontWeight.w700,
                                                fontSize: 15,
                                              ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 4,
                                            ),
                                            decoration: BoxDecoration(
                                              color: color.withValues(
                                                alpha: 0.16,
                                              ),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              v.isPublic
                                                  ? 'Công khai'
                                                  : 'Chưa công khai',
                                              style: TextStyle(
                                                color: color,
                                                fontSize: 11,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        v.displayStatusLabel,
                                        style: TextStyle(
                                          color: color,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        v.displayExplanation,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontSize: 12.5,
                                          height: 1.4,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: 0.05,
                                          ),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          _protectionLabel(v),
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ),
                                      if (v.limitations.isNotEmpty) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          'Lưu ý kỹ thuật: ${v.limitations.join(', ')}',
                                          style: const TextStyle(
                                            color: Colors.amberAccent,
                                            fontSize: 11,
                                          ),
                                        ),
                                      ],
                                      const SizedBox(height: 8),
                                      Text(
                                        'Video: ${v.videoId}${v.jobId != null ? ' · Job: ${v.jobId}' : ''}',
                                        style: const TextStyle(
                                          color: Colors.white38,
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ),
          ),
        ],
      ),
    );
  }
}
