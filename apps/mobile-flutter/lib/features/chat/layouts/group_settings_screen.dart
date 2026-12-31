import '../../../core/router/detail_navigation.dart';
import '../../../core/media/cloudinary_image.dart';
import '../widgets/video_share_card.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cached_network_image/cached_network_image.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/safe_image.dart';
import '../repositories/group_chat_repository.dart';
import '../models/group_ownership.dart';
import 'package:toptop_flutter/features/chat/providers/chat_provider.dart';
import 'package:toptop_flutter/features/chat/widgets/add_members_sheet.dart';

class GroupSettingsScreen extends ConsumerStatefulWidget {
  final String groupId;

  const GroupSettingsScreen({super.key, required this.groupId});

  @override
  ConsumerState<GroupSettingsScreen> createState() =>
      _GroupSettingsScreenState();
}

class _GroupSettingsScreenState extends ConsumerState<GroupSettingsScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final cs = theme.colorScheme;

    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance
          .collection('chats')
          .doc(widget.groupId)
          .snapshots(includeMetadataChanges: true),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Scaffold(
            appBar: DetailAppBar(title: const Text('Thông tin nhóm')),
            body: const Center(child: Text('Không thể truy cập nhóm.')),
          );
        }
        if (!snapshot.hasData || snapshot.data!.metadata.isFromCache) {
          return Scaffold(
            appBar: DetailAppBar(title: const Text('Thông tin nhóm')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        final data = snapshot.data!.data() as Map<String, dynamic>?;
        if (data == null ||
            !(data['memberIds'] is List &&
                (data['memberIds'] as List).contains(
                  FirebaseAuth.instance.currentUser?.uid,
                ))) {
          return Scaffold(
            appBar: DetailAppBar(title: const Text('Thông tin nhóm')),
            body: const Center(child: Text('Không có quyền truy cập nhóm.')),
          );
        }
        final name = data['groupName'] as String? ?? 'Nhóm';
        final avatarUrl = data['avatarUrl'] as String? ?? '';
        final memberIds = List<String>.from(data['memberIds'] ?? []);
        final currentUid = FirebaseAuth.instance.currentUser?.uid;
        final isPinned = (data['pinnedBy'] as Map?)?[currentUid] == true;
        final ownerId = groupOwnerId(data) ?? '';
        final isAdmin = ownerId == currentUid;
        final closed = data['closed'] == true;

        return Scaffold(
          backgroundColor: theme.scaffoldBackgroundColor,
          appBar: DetailAppBar(
            backgroundColor: theme.scaffoldBackgroundColor,
            elevation: 0,
            leading: IconButton(
              icon: Icon(Icons.arrow_back, color: cs.onSurface),
              onPressed: () => leaveDetail(context),
            ),
            title: Text(
              'Thông tin nhóm',
              style: TextStyle(
                color: cs.onSurface,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          body: NestedScrollView(
            headerSliverBuilder: (context, innerBoxIsScrolled) => [
              SliverToBoxAdapter(
                child: Column(
                  children: [
                    const SizedBox(height: 12),
                    // Avatar & Group Title
                    CircleAvatar(
                      radius: 42,
                      backgroundColor: isDark
                          ? AppColors.darkSurface
                          : Colors.grey[200],
                      backgroundImage: SafeImage.isValidUrl(avatarUrl)
                          ? CachedNetworkImageProvider(
                              cloudinaryImageDelivery(
                                avatarUrl,
                                displayWidth: 80,
                              ),
                            )
                          : null,
                      child: !SafeImage.isValidUrl(avatarUrl)
                          ? Icon(
                              Icons.group,
                              size: 42,
                              color: AppColors.primary,
                            )
                          : null,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                        color: cs.onSurface,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${memberIds.length} thành viên',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDark
                            ? AppColors.darkTextSecondary
                            : AppColors.lightTextSecondary,
                      ),
                    ),

                    if (closed)
                      Padding(
                        padding: const EdgeInsets.all(12),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.orange.withAlpha(30),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'Nhóm đã kết thúc. Bạn chỉ có thể xem lịch sử.',
                            style: TextStyle(
                              color: Colors.orange,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ),

                    const SizedBox(height: 16),
                    _buildQuickActions(
                      context,
                      memberIds,
                      isAdmin && !closed,
                      isDark,
                      cs,
                    ),
                    const SizedBox(height: 16),
                    const Divider(height: 1),
                    _buildSettingsList(
                      context,
                      isPinned,
                      isAdmin,
                      closed,
                      isDark,
                      cs,
                    ),
                    const Divider(height: 1),
                  ],
                ),
              ),
              SliverPersistentHeader(
                pinned: true,
                delegate: _SliverAppBarDelegate(
                  TabBar(
                    controller: _tabController,
                    indicatorColor: AppColors.primary,
                    labelColor: AppColors.primary,
                    unselectedLabelColor: isDark
                        ? Colors.white54
                        : Colors.grey[600],
                    tabs: const [
                      Tab(text: 'Thành viên'),
                      Tab(text: 'Video chia sẻ'),
                      Tab(text: 'Hình ảnh'),
                    ],
                  ),
                  isDark ? AppColors.darkBg : AppColors.lightBg,
                ),
              ),
            ],
            body: TabBarView(
              controller: _tabController,
              children: [
                _buildMembersTab(memberIds, ownerId, currentUid, isDark, cs),
                _buildLinksTab(isDark, cs),
                _buildAlbumTab(),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuickActions(
    BuildContext context,
    List<String> memberIds,
    bool canManage,
    bool isDark,
    ColorScheme cs,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        if (canManage)
          _buildActionItem(
            Icons.person_add_outlined,
            'Thêm người',
            isDark,
            cs,
            () {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.transparent,
                builder: (context) => AddMembersSheet(
                  groupId: widget.groupId,
                  existingMemberIds: memberIds,
                ),
              );
            },
          ),
      ],
    );
  }

  Widget _buildActionItem(
    IconData icon,
    String label,
    bool isDark,
    ColorScheme cs,
    VoidCallback onTap,
  ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(8.0),
        child: Column(
          children: [
            CircleAvatar(
              radius: 24,
              backgroundColor: isDark
                  ? AppColors.darkSurface
                  : AppColors.primary.withAlpha(20),
              child: Icon(icon, color: AppColors.primary, size: 22),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: cs.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsList(
    BuildContext context,
    bool isPinned,
    bool isAdmin,
    bool closed,
    bool isDark,
    ColorScheme cs,
  ) {
    return Column(
      children: [
        ListTile(
          leading: Icon(Icons.push_pin_outlined, color: cs.onSurface),
          title: Text(
            'Ghim cuộc trò chuyện',
            style: TextStyle(
              color: cs.onSurface,
              fontWeight: FontWeight.w500,
              fontSize: 14,
            ),
          ),
          trailing: Switch(
            value: isPinned,
            activeColor: AppColors.primary,
            onChanged: closed
                ? null
                : (v) => FirebaseFirestore.instance
                      .collection('chats')
                      .doc(widget.groupId)
                      .update({
                        'pinnedBy.${FirebaseAuth.instance.currentUser!.uid}': v,
                      })
                      .catchError((Object _) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Không thể cập nhật ghim.'),
                            ),
                          );
                        }
                      }),
          ),
        ),
        if (!closed && isAdmin)
          ListTile(
            leading: Icon(Icons.settings_outlined, color: cs.onSurface),
            title: Text(
              'Quản lý quyền nhóm',
              style: TextStyle(
                color: cs.onSurface,
                fontWeight: FontWeight.w500,
                fontSize: 14,
              ),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.push('/group-management/${widget.groupId}'),
          ),
        if (!closed && !isAdmin)
          ListTile(
            leading: const Icon(Icons.logout, color: Colors.red),
            title: const Text(
              'Rời khỏi nhóm',
              style: TextStyle(
                color: Colors.red,
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
            onTap: () => _leaveGroup(context),
          ),
      ],
    );
  }

  Widget _buildMembersTab(
    List<String> memberIds,
    String ownerId,
    String? currentUid,
    bool isDark,
    ColorScheme cs,
  ) {
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 8),
      itemCount: memberIds.length,
      itemBuilder: (context, index) {
        final userId = memberIds[index];
        final profileAsync = ref.watch(chatProfileProvider(userId));
        return profileAsync.when(
          data: (profile) {
            final displayName = profile.username.isNotEmpty
                ? profile.username
                : 'Thành viên';
            final isOwner = userId == ownerId;
            final isSelf = userId == currentUid;

            return ListTile(
              leading: SafeImage(
                imageUrl: profile.avatarUrl,
                width: 40,
                height: 40,
                borderRadius: BorderRadius.circular(20),
                placeholderIcon: Icons.person,
              ),
              title: Row(
                children: [
                  Expanded(
                    child: Text(
                      isSelf ? '$displayName (Bạn)' : displayName,
                      style: TextStyle(
                        color: cs.onSurface,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (isOwner)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withAlpha(30),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: const Text(
                        'Chủ nhóm',
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                ],
              ),
              trailing: const Icon(Icons.chevron_right, size: 18),
              onTap: () {
                if (isSelf) {
                  context.push('/profile');
                } else {
                  context.push('/user/$userId');
                }
              },
            );
          },
          loading: () => const ListTile(title: Text('Đang tải...')),
          error: (_, __) => const SizedBox.shrink(),
        );
      },
    );
  }

  Widget _buildLinksTab(bool isDark, ColorScheme cs) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('chats')
          .doc(widget.groupId)
          .collection('messages')
          .where('type', isEqualTo: 'video_share')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Không tải được video chia sẻ.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return const Center(child: Text('Chưa có video được chia sẻ.'));
        }
        return ListView.builder(
          padding: const EdgeInsets.all(16),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final metadata = docs[index].data()['metadata'];
            final id = metadata is Map ? metadata['videoId'] : null;
            return Align(
              alignment: Alignment.centerLeft,
              child: VideoShareCard(videoId: id is String ? id : ''),
            );
          },
        );
      },
    );
  }

  Widget _buildAlbumTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('chats')
          .doc(widget.groupId)
          .collection('messages')
          .where('type', isEqualTo: 'image')
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return const Center(child: Text('Không thể tải ảnh của nhóm.'));
        }
        if (!snapshot.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snapshot.data!.docs;
        if (docs.isEmpty) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.photo_library_outlined,
                  size: 48,
                  color: Colors.grey,
                ),
                SizedBox(height: 12),
                Text(
                  'Chưa có hình ảnh nào được chia sẻ',
                  style: TextStyle(color: Colors.grey),
                ),
              ],
            ),
          );
        }
        return GridView.builder(
          padding: const EdgeInsets.all(4),
          gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 3,
            crossAxisSpacing: 4,
            mainAxisSpacing: 4,
          ),
          itemCount: docs.length,
          itemBuilder: (context, index) {
            final data = docs[index].data() as Map<String, dynamic>;
            final url = data['message'] as String? ?? '';
            return SafeImage(imageUrl: url, fit: BoxFit.cover);
          },
        );
      },
    );
  }

  Future<void> _leaveGroup(BuildContext context) async {
    final currentUid = FirebaseAuth.instance.currentUser?.uid;
    if (currentUid == null) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Rời khỏi nhóm?'),
        content: const Text('Bạn sẽ không còn nhận được tin nhắn từ nhóm này.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Hủy'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Rời nhóm'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await GroupChatRepository(
          FirebaseFirestore.instance,
        ).changeMembers(widget.groupId, [currentUid], add: false);
        if (context.mounted) context.go('/inbox');
      } catch (_) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Không thể rời nhóm. Chủ nhóm cần kết thúc nhóm trước.',
              ),
            ),
          );
        }
      }
    }
  }
}

class _SliverAppBarDelegate extends SliverPersistentHeaderDelegate {
  _SliverAppBarDelegate(this._tabBar, this._bgColor);

  final TabBar _tabBar;
  final Color _bgColor;

  @override
  double get minExtent => _tabBar.preferredSize.height;
  @override
  double get maxExtent => _tabBar.preferredSize.height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return Container(color: _bgColor, child: _tabBar);
  }

  @override
  bool shouldRebuild(_SliverAppBarDelegate oldDelegate) => true;
}
