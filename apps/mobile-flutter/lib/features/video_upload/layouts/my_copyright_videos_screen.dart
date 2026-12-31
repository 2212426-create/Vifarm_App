import 'dart:async';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/services/cloudinary_media_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../auth/providers/auth_provider.dart';
import '../../auth/providers/local_demo_auth_provider.dart';
import '../../auth/widgets/local_demo_login_sheet.dart';
import '../providers/upload_provider.dart';
import '../services/copyright_coordinator_service.dart';
import 'video_copyright_detail_sheet.dart';

// Keyed by owner so a new account never inherits the prior owner's AsyncValue.
final creatorCopyrightVideosProvider = StreamProvider.autoDispose
    .family<List<CoordinatorVideoStatus>, String>((ref, uid) {
      final user = ref.watch(currentUserProvider);
      if (uid.isEmpty || user?.uid != uid) return Stream.value(const []);
      return ref.watch(firebaseCopyrightServiceProvider).watchMyVideos(uid);
    });

/// Màn hình theo dõi trạng thái video & bản quyền của Creator (WP4).
/// Hiển thị các trạng thái đơn giản, không chứa thông số kỹ thuật nội bộ.
class MyCopyrightVideosScreen extends ConsumerStatefulWidget {
  final String? focusVideoId;
  final int? expectedAssetVersion;
  const MyCopyrightVideosScreen({
    super.key,
    this.focusVideoId,
    this.expectedAssetVersion,
  });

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
  int _refreshGeneration = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(isLocalDemoModeProvider)) {
        _refresh(silent: false);
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _refreshGeneration++;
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
    final isLocalDemo = ref.read(isLocalDemoModeProvider);
    if (isLocalDemo) {
      await _refreshLocalDemo(silent: silent);
      return;
    }

    final uid = ref.read(currentUserProvider)?.uid;
    if (uid != null) ref.invalidate(creatorCopyrightVideosProvider(uid));
  }

  Future<void> _refreshLocalDemo({bool silent = false}) async {
    final generation = ++_refreshGeneration;
    _pollTimer?.cancel();
    final demoAuth = ref.read(localDemoAuthProvider);
    if (!demoAuth.isLoggedIn) {
      if (mounted) {
        setState(() {
          _loading = false;
          _videos = const [];
          _error =
              'Vui lòng đăng nhập tài khoản Local Demo để xem danh sách video.';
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
      if (!mounted ||
          generation != _refreshGeneration ||
          ref.read(localDemoAuthProvider).token != demoAuth.token) {
        return;
      }
      setState(() {
        _videos = items;
        _loading = false;
        _error = null;
      });
      _scheduleAutoPollIfNeeded(items);
    } on CoordinatorApiException catch (e) {
      if (!mounted ||
          generation != _refreshGeneration ||
          ref.read(localDemoAuthProvider).token != demoAuth.token) {
        return;
      }
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (_) {
      if (!mounted ||
          generation != _refreshGeneration ||
          ref.read(localDemoAuthProvider).token != demoAuth.token) {
        return;
      }
      setState(() {
        _loading = false;
        _error = 'Không thể kết nối máy chủ thử nghiệm.';
      });
    }
  }

  Color _statusColor(CoordinatorVideoStatus v) {
    if (v.moderationStatus == 'approved' && v.isPublic) {
      return Colors.greenAccent;
    }
    if (v.isAppealPending) {
      return Colors.amberAccent;
    }
    if (v.isRestrictedOrRejected || v.isWorkerError) {
      return Colors.redAccent;
    }
    if (v.isWaitingHumanReview) {
      return Colors.lightBlueAccent;
    }
    return AppTheme.primaryColor;
  }

  String _protectionLabel(CoordinatorVideoStatus v) {
    switch (v.copyrightProtectionStatus) {
      case 'protected':
        return 'Bảo vệ bản quyền: Đã bật';
      case 'pending_approval':
      case 'pending_protection':
        return 'Bảo vệ bản quyền: Chờ xác nhận';
      case 'rejected':
      case 'denied':
        return 'Bảo vệ bản quyền: Không được cấp';
      case 'revoked':
        return 'Bảo vệ bản quyền: Đã thu hồi';
      default:
        return v.copyrightProtectionRequested
            ? 'Đã đăng ký bảo vệ bản quyền'
            : 'Chưa đăng ký bảo vệ bản quyền';
    }
  }

  void _openDetail(
    CoordinatorVideoStatus v, {
    required String viewerUid,
    required String viewerUsername,
    required bool isLocalDemo,
  }) {
    showVideoCopyrightDetailSheet(
      context,
      video: v,
      viewerUid: viewerUid,
      viewerUsername: viewerUsername,
      isLocalDemo: isLocalDemo,
    );
  }

  @override
  Widget build(BuildContext context) {
    final isLocalDemo = ref.watch(isLocalDemoModeProvider);
    final demoAuth = ref.watch(localDemoAuthProvider);
    final firebaseUser = isLocalDemo ? null : ref.watch(currentUserProvider);
    final uploadState = ref.watch(uploadStateProvider);
    if (!isLocalDemo) {
      final videos = ref.watch(
        creatorCopyrightVideosProvider(firebaseUser?.uid ?? ''),
      );
      _videos = videos.valueOrNull ?? const [];
      _loading = videos.isLoading;
      _error = firebaseUser == null
          ? 'Vui l\u00f2ng \u0111\u0103ng nh\u1eadp \u0111\u1ec3 xem video c\u1ee7a b\u1ea1n.'
          : videos.hasError
          ? 'Kh\u00f4ng t\u1ea3i \u0111\u01b0\u1ee3c video. Vui l\u00f2ng th\u1eed l\u1ea1i.'
          : null;
    }
    final viewerUid = isLocalDemo && demoAuth.isLoggedIn
        ? demoAuth.user!.userId
        : (firebaseUser?.uid ?? '');
    final viewerUsername = isLocalDemo && demoAuth.isLoggedIn
        ? demoAuth.user!.username
        : (firebaseUser?.displayName ??
              firebaseUser?.email?.split('@').first ??
              '');
    final displayedVideos = widget.focusVideoId == null
        ? _videos
        : _videos
              .where((video) => video.videoId == widget.focusVideoId)
              .toList();
    final versionChanged =
        displayedVideos.isNotEmpty &&
        widget.expectedAssetVersion != null &&
        displayedVideos.first.assetVersion != widget.expectedAssetVersion;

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
          if (isLocalDemo || AppConstants.localDemoMode)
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
          if (isLocalDemo && demoAuth.isLoggedIn)
            _buildHeaderBanner(
              title:
                  '${demoAuth.user!.displayName} (@${demoAuth.user!.username})',
              subtitle: 'Tài khoản thử nghiệm',
            )
          else if (!isLocalDemo && firebaseUser != null)
            _buildHeaderBanner(
              title: firebaseUser.displayName?.isNotEmpty == true
                  ? firebaseUser.displayName!
                  : (firebaseUser.email ?? 'Tài khoản ViFarm'),
              subtitle: 'Quản lý trạng thái đăng tải và khiếu nại bản quyền',
            ),
          if (uploadState.simpleStage == SimpleUploadStage.uploading ||
              uploadState.simpleStage == SimpleUploadStage.preparing)
            _buildActiveUploadBanner(uploadState),
          if (widget.focusVideoId != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      versionChanged
                          ? 'Thông báo thuộc phiên bản ${widget.expectedAssetVersion}; video đã có phiên bản mới. Hãy xem trạng thái hiện tại trước khi thao tác.'
                          : 'Video được liên kết từ thông báo${widget.expectedAssetVersion == null ? '' : ' · phiên bản ${widget.expectedAssetVersion}'}.',
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                  TextButton(
                    onPressed: () => context.go('/my-copyright-videos'),
                    child: const Text('Tất cả video'),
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
                            onPressed: () {
                              if (isLocalDemo && !demoAuth.isLoggedIn) {
                                showLocalDemoLoginSheet(context);
                              } else if (!isLocalDemo && firebaseUser == null) {
                                context.go('/auth');
                              } else {
                                _refresh(silent: false);
                              }
                            },
                            child: Text(
                              isLocalDemo && !demoAuth.isLoggedIn
                                  ? 'Đăng nhập Local Demo'
                                  : (!isLocalDemo && firebaseUser == null
                                        ? 'Đăng nhập ViFarm'
                                        : 'Thử lại'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : displayedVideos.isEmpty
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
                        Text(
                          widget.focusVideoId == null
                              ? 'Tài khoản này chưa đăng video nào.'
                              : 'Video đã xóa, không tồn tại hoặc không còn thuộc tài khoản này.',
                          style: const TextStyle(color: Colors.white60),
                        ),
                        const SizedBox(height: 12),
                        ElevatedButton.icon(
                          onPressed: () => context.push('/camera'),
                          icon: const Icon(Icons.add),
                          label: const Text('Đăng video mới'),
                        ),
                      ],
                    ),
                  )
                : RefreshIndicator(
                    onRefresh: () => _refresh(silent: false),
                    child: ListView.separated(
                      padding: const EdgeInsets.all(16),
                      itemCount: displayedVideos.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 12),
                      itemBuilder: (context, index) {
                        final v = displayedVideos[index];
                        final color = _statusColor(v);
                        final thumbUrl = (v.thumbnailUrl ?? '').isNotEmpty
                            ? v.thumbnailUrl!
                            : CloudinaryMediaUrlBuilder.buildThumbnailUrl(
                                v.ownerVideoUri ?? '',
                              );

                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _openDetail(
                            v,
                            viewerUid: viewerUid,
                            viewerUsername: viewerUsername,
                            isLocalDemo: isLocalDemo,
                          ),
                          child: Container(
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1A1B20),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: color.withValues(alpha: 0.45),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(8),
                                      child: Container(
                                        width: 54,
                                        height: 74,
                                        color: Colors.white10,
                                        child: thumbUrl.isNotEmpty
                                            ? CachedNetworkImage(
                                                imageUrl: thumbUrl,
                                                fit: BoxFit.cover,
                                                errorWidget: (_, __, ___) =>
                                                    const Icon(
                                                      Icons.videocam_outlined,
                                                      color: Colors.white38,
                                                    ),
                                              )
                                            : const Icon(
                                                Icons.videocam_outlined,
                                                color: Colors.white38,
                                              ),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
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
                                                      : 'Video của tôi',
                                                  maxLines: 2,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w700,
                                                    fontSize: 15,
                                                  ),
                                                ),
                                              ),
                                              const SizedBox(width: 8),
                                              Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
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
                                                  v.creatorStatusLabel,
                                                  style: TextStyle(
                                                    color: color,
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            v.creatorExplanation,
                                            maxLines: 3,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              color: Colors.white70,
                                              fontSize: 12.5,
                                              height: 1.4,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 6,
                                        ),
                                        decoration: BoxDecoration(
                                          color: Colors.white.withValues(
                                            alpha: 0.05,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                        ),
                                        child: Text(
                                          _protectionLabel(v),
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 11.5,
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    TextButton(
                                      onPressed: () => _openDetail(
                                        v,
                                        viewerUid: viewerUid,
                                        viewerUsername: viewerUsername,
                                        isLocalDemo: isLocalDemo,
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: AppTheme.primaryColor,
                                      ),
                                      child: Text(
                                        v.isRestrictedOrRejected
                                            ? 'Khiếu nại / Thay thế'
                                            : 'Chi tiết',
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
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

  Widget _buildActiveUploadBanner(UploadState uploadState) {
    final pct = uploadState.realUploadPercent;
    final isUploading = uploadState.simpleStage == SimpleUploadStage.uploading;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 6, 16, 4),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppTheme.primaryColor.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AppTheme.primaryColor.withValues(alpha: 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isUploading ? 'Đang tải — $pct%' : 'Đang tải',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 13,
            ),
          ),
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: isUploading ? uploadState.progress.clamp(0.0, 1.0) : null,
            color: AppTheme.primaryColor,
            backgroundColor: Colors.white12,
          ),
        ],
      ),
    );
  }

  Widget _buildHeaderBanner({required String title, required String subtitle}) {
    return Container(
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
                  title,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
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
    );
  }
}
