import '../../../core/router/detail_navigation.dart';
import '../../auth/models/session_model.dart';
import '../../auth/layouts/session_screen.dart';
import 'package:toptop_flutter/core/router/auth_navigation.dart';
import '../../../shared/widgets/follow_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../shared/widgets/safe_avatar.dart';
import '../../../shared/widgets/safe_image.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/share_button.dart';
import '../../../shared/widgets/universal_share_bottom_sheet.dart';
import '../../../shared/widgets/shimmer_loading.dart';
import '../../auth/providers/auth_provider.dart';
import '../../farm_journal/repositories/journal_repository.dart';
import '../../saved_techniques/repositories/saved_techniques_repository.dart';
import '../../store/providers/app_mode_provider.dart';
import '../../store/repositories/store_repository.dart';
import '../../video_feed/providers/video_provider.dart';
import '../providers/profile_provider.dart';
import '../widgets/avatar_preview_dialog.dart';

/// Màn hình Hồ Sơ "Cá Nhân" & Người Dùng Khác
class ProfileScreen extends ConsumerStatefulWidget {
  final String? userId;

  const ProfileScreen({super.key, this.userId});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final TextEditingController _bioController = TextEditingController();
  final bool _isEditingBio = false;

  @override
  void dispose() {
    _bioController.dispose();
    super.dispose();
  }

  void _showSettingsBottomSheet(BuildContext context) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;

    showModalBottomSheet(
      context: context,
      backgroundColor: theme.colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 16),
              ListTile(
                leading: Icon(Icons.video_library_outlined, color: onSurface),
                title: Text(
                  'Video của tôi & Bản quyền',
                  style: TextStyle(color: onSurface),
                ),
                onTap: () {
                  Navigator.pop(context);
                  context.push('/my-videos');
                },
              ),
              ListTile(
                leading: Icon(Icons.settings, color: onSurface),
                title: Text(
                  'Cài đặt & Quyền riêng tư',
                  style: TextStyle(color: onSurface),
                ),
                onTap: () {
                  Navigator.pop(context);
                  context.push('/settings');
                },
              ),
              ListTile(
                leading: const Icon(Icons.logout, color: AppTheme.primaryColor),
                title: const Text(
                  'Đăng xuất',
                  style: TextStyle(color: AppTheme.primaryColor),
                ),
                onTap: () async {
                  Navigator.pop(context);
                  await ref.read(authNotifierProvider.notifier).signOut();
                },
              ),
              const SizedBox(height: 8),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final identity = ref.watch(authStateProvider);
    if (widget.userId == null &&
        (identity.isLoading ||
            identity.valueOrNull != null &&
                ref.watch(currentUserProvider) == null)) {
      return const SessionScreen();
    }
    final currentUser = ref.watch(currentUserProvider);
    final profileId = widget.userId ?? currentUser?.uid ?? '';
    final isMe = profileId == currentUser?.uid;

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;
    final bgColor = theme.scaffoldBackgroundColor;
    final onSurface = cs.onSurface;
    final divColor = isDark ? const Color(0xFF333333) : const Color(0xFFE3E3E4);
    final btnBgColor = isDark
        ? const Color(0xFF242428)
        : const Color(0xFFF1F1F3);

    if (profileId.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Cá nhân')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.person_outline, size: 72),
                const SizedBox(height: 12),
                const Text(
                  'Đăng nhập ViFarm để quản lý hồ sơ và nội dung của bạn.',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => requestAuthentication(context),
                  child: const Text('Đăng nhập'),
                ),
                const SizedBox(height: 4),
                TextButton(
                  onPressed: () => context.go('/auth/signup?from=%2Fmy-farm'),
                  child: const Text('Đăng ký'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final profileState = ref.watch(userProfileStreamProvider(profileId));
    final videosState = ref.watch(userVideosStreamProvider(profileId));
    final storeState = ref.watch(userStoreStreamProvider(profileId));

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        backgroundColor: bgColor,
        elevation: 0,
        centerTitle: true,
        leading: !isMe
            ? IconButton(
                icon: Icon(Icons.arrow_back, color: onSurface),
                onPressed: () => leaveDetail(context),
              )
            : null,
        title: profileState.when(
          data: (profile) => Text(
            isMe
                ? 'Cá Nhân'
                : (profile?.fullname.isNotEmpty == true
                      ? profile!.fullname
                      : 'Hồ sơ'),
            style: TextStyle(
              color: onSurface,
              fontWeight: FontWeight.bold,
              fontSize: 18,
            ),
          ),
          loading: () => const SizedBox(),
          error: (error, _) => const SizedBox(),
        ),
        actions: [
          if (profileState.valueOrNull != null)
            ShareButton(
              content: ShareContentModel.fromProfile(profileState.valueOrNull!),
            ),
          if (isMe)
            IconButton(
              icon: Icon(Icons.menu, color: onSurface),
              onPressed: () => _showSettingsBottomSheet(context),
            ),
        ],
      ),
      body: profileState.when(
        data: (profile) {
          if (profile == null) {
            return Center(
              child: Text(
                'Hồ sơ không tồn tại hoặc đã bị xóa.',
                style: TextStyle(color: onSurface.withValues(alpha: 0.7)),
              ),
            );
          }

          if (!_isEditingBio && _bioController.text != profile.bio) {
            _bioController.text = profile.bio;
          }

          return RefreshIndicator(
            onRefresh: () async {
              ref.invalidate(userProfileStreamProvider(profileId));
              ref.invalidate(
                followCountProvider((uid: profileId, relation: 'followers')),
              );
              ref.invalidate(
                followCountProvider((uid: profileId, relation: 'following')),
              );
            },
            color: AppColors.primary,
            child: SingleChildScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const SizedBox(height: 12),

                  // 1. Avatar
                  GestureDetector(
                    onTap: () {
                      showDialog(
                        context: context,
                        builder: (context) =>
                            AvatarPreviewDialog(avatarUrl: profile.avatarUrl),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        gradient: AppColors.brandGradient,
                      ),
                      child: SafeAvatar(
                        name: profile.username,
                        imageUrl: profile.avatarUrl,
                        radius: 42,
                        backgroundColor: bgColor,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),

                  // 2. Full Name & Username
                  if (profile.fullname.isNotEmpty)
                    Text(
                      profile.fullname,
                      style: TextStyle(
                        color: onSurface,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  Text(
                    '@${profile.username}',
                    style: TextStyle(
                      color: isDark ? Colors.grey[400] : Colors.grey[600],
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 12),

                  // 3. Bio
                  if (profile.bio.isNotEmpty || isMe)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Text(
                        profile.bio.isNotEmpty
                            ? profile.bio
                            : 'Chưa có tiểu sử.',
                        style: TextStyle(
                          color: onSurface.withValues(alpha: 0.8),
                          fontSize: 13,
                          height: 1.3,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  const SizedBox(height: 16),

                  // 4. Stats Row
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 24),
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: _buildMetricItem(
                            label: 'Đang theo dõi',
                            value: ref
                                .watch(
                                  followCountProvider((
                                    uid: profileId,
                                    relation: 'following',
                                  )),
                                )
                                .when(
                                  data: (value) => '$value',
                                  loading: () => '…',
                                  error: (_, _) => '—',
                                ),
                            onTap: () =>
                                context.push('/user/$profileId/following'),
                          ),
                        ),
                        _buildDivider(),
                        Expanded(
                          child: _buildMetricItem(
                            label: 'Người theo dõi',
                            value: ref
                                .watch(
                                  followCountProvider((
                                    uid: profileId,
                                    relation: 'followers',
                                  )),
                                )
                                .when(
                                  data: (value) => '$value',
                                  loading: () => '…',
                                  error: (_, _) => '—',
                                ),
                            onTap: () =>
                                context.push('/user/$profileId/followers'),
                          ),
                        ),
                        _buildDivider(),
                        Expanded(
                          child: _buildMetricItem(
                            label: 'Lượt thích',
                            value: profile.likes.toString(),
                            onTap: null,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 5. Main Action Buttons
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: isMe
                        ? Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () =>
                                      context.push('/profile/edit'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: onSurface,
                                    side: BorderSide.none,
                                    backgroundColor: btnBgColor,
                                  ),
                                  child: const Text(
                                    'Sửa hồ sơ',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () => context.push('/settings'),
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: onSurface,
                                    side: BorderSide.none,
                                    backgroundColor: btnBgColor,
                                  ),
                                  child: const Text(
                                    'Cài đặt',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          )
                        : Row(
                            children: [
                              Expanded(
                                child: FollowButton(
                                  targetUid: profileId,
                                  targetUsername: profile.username,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () {
                                    if (currentUser == null) {
                                      requestAuthentication(context);
                                      return;
                                    }
                                    context.push(
                                      '/chat/$profileId?name=${Uri.encodeComponent(profile.username)}',
                                    );
                                  },
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: onSurface,
                                    side: BorderSide.none,
                                    backgroundColor: btnBgColor,
                                  ),
                                  child: const Text(
                                    'Nhắn tin',
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                  ),
                  const SizedBox(height: 16),

                  if (isMe)
                    Card(
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        children: [
                          ListTile(
                            leading: const Icon(Icons.receipt_long),
                            title: const Text(
                              'Đơn mua của tôi / Theo dõi đơn hàng',
                            ),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => context.push('/orders'),
                          ),
                          ListTile(
                            leading: const Icon(Icons.location_on_outlined),
                            title: const Text('Địa chỉ nhận hàng'),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => context.push('/addresses'),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 12),

                  // 6. Linked Store Card
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: storeState.when(
                      data: (store) {
                        if (store == null && isMe) {
                          return _buildStoreCardTile(
                            title: 'Đăng ký bán hàng',
                            subtitle: 'Mở gian hàng nông sản, vật tư',
                            buttonText: 'Đăng ký ngay',
                            color: AppColors.primary,
                            onPressed: () => context.push('/store/register'),
                          );
                        }

                        if (store != null) {
                          if (isMe) {
                            if (store.status == 'draft') {
                              return _buildStoreCardTile(
                                title: 'Hồ sơ gian hàng dở dang',
                                subtitle: 'Bạn có bản nháp chưa gửi',
                                buttonText: 'Tiếp tục',
                                color: AppColors.warning,
                                onPressed: () =>
                                    context.push('/store/register'),
                              );
                            }

                            if (store.status == 'pending') {
                              return _buildStoreCardTile(
                                title: 'Hồ sơ gian hàng đang chờ xét duyệt',
                                subtitle: store.storeName,
                                buttonText: 'Xem hồ sơ',
                                color: Colors.orange,
                                onPressed: () =>
                                    context.push('/store/register'),
                              );
                            }

                            if (store.status == 'needs_changes') {
                              return _buildStoreCardTile(
                                title: 'Cần bổ sung thông tin hồ sơ',
                                subtitle:
                                    store.rejectionReason ??
                                    'Vui lòng kiểm tra lại thông tin',
                                buttonText: 'Cập nhật',
                                color: Colors.redAccent,
                                onPressed: () =>
                                    context.push('/store/register'),
                              );
                            }

                            if (store.isApproved) {
                              return _buildStoreCardTile(
                                title: 'Gian hàng: ${store.storeName}',
                                subtitle: store.storeType == 'individual'
                                    ? 'Cá nhân / Nhà vườn'
                                    : 'Đơn vị kinh doanh',
                                buttonText: 'Vào Gian Hàng',
                                color: AppColors.primary,
                                onPressed: () async {
                                  final success = await ref
                                      .read(appModeProvider.notifier)
                                      .switchToSellerMode();
                                  if (success && context.mounted) {
                                    context.go('/seller/overview');
                                  }
                                },
                              );
                            }
                          } else if (store.isApproved) {
                            return _buildStoreCardTile(
                              title: store.storeName,
                              subtitle: store.storeType == 'individual'
                                  ? 'Cá nhân / Nhà vườn'
                                  : 'Đơn vị kinh doanh',
                              buttonText: 'Xem Gian Hàng',
                              color: AppColors.primary,
                              onPressed: () =>
                                  context.push('/store/${store.storeId}'),
                            );
                          }
                        }

                        return const SizedBox.shrink();
                      },
                      loading: () => const SizedBox.shrink(),
                      error: (e, s) => const SizedBox.shrink(),
                    ),
                  ),
                  const SizedBox(height: 16),

                  // 7. Content Tabs (Videos | Đã thích | Nhật ký | Kho kỹ thuật)
                  Divider(color: divColor, height: 1),
                  DefaultTabController(
                    length: isMe ? 4 : 2,
                    child: Column(
                      children: [
                        TabBar(
                          isScrollable: true,
                          tabAlignment: TabAlignment.start,
                          labelColor: AppColors.primary,
                          unselectedLabelColor: Colors.grey,
                          indicatorColor: AppColors.primary,
                          tabs: [
                            const Tab(text: 'Videos'),
                            if (isMe) const Tab(text: 'Đã thích'),
                            const Tab(text: 'Nhật ký'),
                            if (isMe) const Tab(text: 'Kho Kỹ Thuật'),
                          ],
                        ),
                        SizedBox(
                          height: 380,
                          child: TabBarView(
                            children: [
                              // Tab 1: Video Grid
                              videosState.when(
                                data: (videos) {
                                  if (videos.isEmpty) {
                                    return const Center(
                                      child: Text(
                                        'Chưa có video nào.',
                                        style: TextStyle(color: Colors.grey),
                                      ),
                                    );
                                  }
                                  return GridView.builder(
                                    padding: const EdgeInsets.all(8),
                                    gridDelegate:
                                        const SliverGridDelegateWithFixedCrossAxisCount(
                                          crossAxisCount: 3,
                                          childAspectRatio: 3 / 4,
                                          crossAxisSpacing: 4,
                                          mainAxisSpacing: 4,
                                        ),
                                    itemCount: videos.length,
                                    itemBuilder: (context, index) {
                                      final video = videos[index];
                                      return GestureDetector(
                                        onTap: () => context.push(
                                          '/video/${video.videoId}',
                                        ),
                                        child: Stack(
                                          fit: StackFit.expand,
                                          children: [
                                            SafeImage(
                                              imageUrl: video.thumbnailUri,
                                              fit: BoxFit.cover,
                                              placeholderIcon:
                                                  Icons.play_circle_outline,
                                            ),
                                            Positioned(
                                              left: 6,
                                              bottom: 6,
                                              child: Row(
                                                children: [
                                                  const Icon(
                                                    Icons.play_arrow,
                                                    color: Colors.white,
                                                    size: 14,
                                                  ),
                                                  Text(
                                                    '${video.watchCount}',
                                                    style: const TextStyle(
                                                      color: Colors.white,
                                                      fontSize: 11,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  );
                                },
                                loading: () => const ShimmerVideoGrid(),
                                error: (err, stack) =>
                                    Center(child: Text('Lỗi: $err')),
                              ),

                              // Tab 2: Liked Videos (Private to account owner ONLY)
                              if (isMe)
                                Consumer(
                                  builder: (context, ref, child) {
                                    final likedAsync = ref.watch(
                                      userLikedVideosStreamProvider(profileId),
                                    );

                                    return likedAsync.when(
                                      data: (likedVideos) {
                                        if (likedVideos.isEmpty) {
                                          return const Center(
                                            child: Column(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.favorite_border,
                                                  size: 48,
                                                  color: Colors.grey,
                                                ),
                                                SizedBox(height: 8),
                                                Text(
                                                  'Chưa thích video nào.',
                                                  style: TextStyle(
                                                    color: Colors.grey,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          );
                                        }

                                        return GridView.builder(
                                          padding: const EdgeInsets.all(8),
                                          gridDelegate:
                                              const SliverGridDelegateWithFixedCrossAxisCount(
                                                crossAxisCount: 3,
                                                childAspectRatio: 3 / 4,
                                                crossAxisSpacing: 4,
                                                mainAxisSpacing: 4,
                                              ),
                                          itemCount: likedVideos.length,
                                          itemBuilder: (context, index) {
                                            final video = likedVideos[index];
                                            final thumbUrl =
                                                video.thumbnailUri.isNotEmpty
                                                ? video.thumbnailUri
                                                : (video.videoUri.contains(
                                                        'cloudinary.com',
                                                      )
                                                      ? video.videoUri
                                                            .replaceAll(
                                                              '.mp4',
                                                              '.jpg',
                                                            )
                                                      : null);
                                            return GestureDetector(
                                              onTap: () => context.push(
                                                '/video/${video.videoId}',
                                              ),
                                              child: Stack(
                                                fit: StackFit.expand,
                                                children: [
                                                  SafeImage(
                                                    imageUrl: thumbUrl,
                                                    fit: BoxFit.cover,
                                                    placeholderIcon: Icons
                                                        .play_circle_outline,
                                                  ),
                                                  Positioned(
                                                    left: 4,
                                                    bottom: 4,
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 4,
                                                            vertical: 2,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: Colors.black54,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              4,
                                                            ),
                                                      ),
                                                      child: Row(
                                                        children: [
                                                          const Icon(
                                                            Icons.favorite,
                                                            color: AppColors
                                                                .primary,
                                                            size: 12,
                                                          ),
                                                          const SizedBox(
                                                            width: 2,
                                                          ),
                                                          Text(
                                                            '${video.totalLikes}',
                                                            style:
                                                                const TextStyle(
                                                                  color: Colors
                                                                      .white,
                                                                  fontSize: 10,
                                                                ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            );
                                          },
                                        );
                                      },
                                      loading: () => const ShimmerVideoGrid(),
                                      error: (e, s) => Center(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Text(
                                              'Không tải được video đã thích: $e',
                                            ),
                                            const SizedBox(height: 8),
                                            TextButton(
                                              onPressed: () => ref.invalidate(
                                                userLikedVideosStreamProvider(
                                                  profileId,
                                                ),
                                              ),
                                              child: const Text('Thử lại'),
                                            ),
                                          ],
                                        ),
                                      ),
                                    );
                                  },
                                ),

                              // Tab 3: Farm Journals
                              Consumer(
                                builder: (context, ref, child) {
                                  final journalsAsync = isMe
                                      ? ref.watch(
                                          userJournalsStreamProvider(profileId),
                                        )
                                      : ref.watch(publicJournalsStreamProvider);

                                  return journalsAsync.when(
                                    skipLoadingOnRefresh: false,
                                    skipError: false,
                                    data: (journals) {
                                      final list = isMe
                                          ? journals
                                          : journals
                                                .where(
                                                  (j) =>
                                                      j.ownerId == profileId &&
                                                      j.privacy == 'public',
                                                )
                                                .toList();

                                      if (list.isEmpty) {
                                        return Center(
                                          child: Text(
                                            isMe
                                                ? 'Bạn chưa có nhật ký mùa vụ.'
                                                : 'Chưa có nhật ký mùa vụ công khai nào.',
                                            style: const TextStyle(
                                              color: Colors.grey,
                                            ),
                                          ),
                                        );
                                      }

                                      return ListView.builder(
                                        padding: const EdgeInsets.all(8),
                                        itemCount: list.length,
                                        itemBuilder: (context, index) {
                                          final j = list[index];
                                          return Card(
                                            child: ListTile(
                                              title: Text(
                                                j.name,
                                                style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  fontSize: 14,
                                                ),
                                              ),
                                              subtitle: Text(
                                                '🌱 ${j.crop} • ${j.region}',
                                              ),
                                              trailing: const Icon(
                                                Icons.chevron_right,
                                              ),
                                              onTap: () => context.push(
                                                '/journal/${j.id}',
                                              ),
                                            ),
                                          );
                                        },
                                      );
                                    },
                                    loading: () => const Center(
                                      child: CircularProgressIndicator(),
                                    ),
                                    error: (e, s) => Center(
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Text(
                                            'Chưa thể xác minh quyền xem nhật ký.',
                                          ),
                                          TextButton(
                                            onPressed: () {
                                              if (isMe) {
                                                ref.invalidate(
                                                  userJournalsStreamProvider(
                                                    profileId,
                                                  ),
                                                );
                                              } else {
                                                ref.invalidate(
                                                  publicJournalsStreamProvider,
                                                );
                                              }
                                            },
                                            child: const Text('Thử lại'),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
                              ),

                              // Tab 4: Saved Techniques (Private area ONLY for own profile)
                              if (isMe)
                                Consumer(
                                  builder: (context, ref, child) {
                                    final savedAsync = ref.watch(
                                      savedTechniquesStreamProvider(profileId),
                                    );

                                    return savedAsync.when(
                                      data: (videos) {
                                        if (videos.isEmpty) {
                                          return const Center(
                                            child: Text(
                                              'Chưa có kỹ thuật nào được lưu trong kho.',
                                              style: TextStyle(
                                                color: Colors.grey,
                                              ),
                                            ),
                                          );
                                        }

                                        return ListView.builder(
                                          padding: const EdgeInsets.all(8),
                                          itemCount: videos.length,
                                          itemBuilder: (context, index) {
                                            final v = videos[index];
                                            return Card(
                                              child: ListTile(
                                                leading: const Icon(
                                                  Icons.bookmark,
                                                  color: AppColors.primary,
                                                ),
                                                title: Text(
                                                  v.description.isNotEmpty
                                                      ? v.description
                                                      : 'Kỹ thuật canh tác',
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                subtitle: Text(
                                                  '🌱 ${v.crop ?? "Nông nghiệp"} • @${v.username}',
                                                ),
                                                onTap: () => context.push(
                                                  '/video/${v.videoId}',
                                                ),
                                              ),
                                            );
                                          },
                                        );
                                      },
                                      loading: () => const Center(
                                        child: CircularProgressIndicator(),
                                      ),
                                      error: (e, s) =>
                                          Center(child: Text('Lỗi: $e')),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(sessionErrorMessage(err)),
              TextButton(
                onPressed: () =>
                    ref.invalidate(userProfileStreamProvider(profileId)),
                child: const Text('Thử lại'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStoreCardTile({
    required String title,
    required String subtitle,
    required String buttonText,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(Icons.storefront, color: color, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: const TextStyle(fontSize: 12, color: Colors.grey),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: color,
                minimumSize: const Size(96, 36),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              onPressed: onPressed,
              child: Text(
                buttonText,
                style: const TextStyle(fontSize: 12, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMetricItem({
    required String label,
    required String value,
    required VoidCallback? onTap,
  }) {
    return InkWell(
      onTap: onTap,
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
          ),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: Colors.grey, fontSize: 11)),
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return Container(height: 24, width: 1, color: Colors.grey[300]);
  }
}
