import '../../../core/router/detail_navigation.dart';
import '../repositories/profile_repository.dart' show UnavailableFollowProfile;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../shared/widgets/follow_button.dart';
import '../../../shared/widgets/safe_avatar.dart';
import '../../auth/models/profile_model.dart';
import '../providers/profile_provider.dart';

class FollowListScreen extends ConsumerStatefulWidget {
  final String userId;
  final int initialTabIndex;
  const FollowListScreen({
    super.key,
    required this.userId,
    required this.initialTabIndex,
  });
  @override
  ConsumerState<FollowListScreen> createState() => _FollowListScreenState();
}

class _FollowListScreenState extends ConsumerState<FollowListScreen> {
  int _limit = 50;
  String get userId => widget.userId;
  int get initialTabIndex => widget.initialTabIndex;
  @override
  Widget build(BuildContext context) {
    final profile = ref.watch(userProfileStreamProvider(userId));
    return DefaultTabController(
      length: 2,
      initialIndex: initialTabIndex,
      child: Scaffold(
        appBar: DetailAppBar(
          title: Text(profile.valueOrNull?.username ?? 'Kết nối nhà nông'),
          bottom: const TabBar(
            tabs: [
              Tab(text: 'Đang theo dõi'),
              Tab(text: 'Người theo dõi'),
            ],
          ),
        ),
        body: TabBarView(
          children: [
            _list(
              context,
              ref,
              ref.watch(
                connectionListProvider((
                  uid: userId,
                  relation: 'following',
                  limit: _limit,
                )),
              ),
              () => ref.invalidate(
                connectionListProvider((
                  uid: userId,
                  relation: 'following',
                  limit: _limit,
                )),
              ),
              'Bạn chưa theo dõi ai.',
            ),
            _list(
              context,
              ref,
              ref.watch(
                connectionListProvider((
                  uid: userId,
                  relation: 'followers',
                  limit: _limit,
                )),
              ),
              () => ref.invalidate(
                connectionListProvider((
                  uid: userId,
                  relation: 'followers',
                  limit: _limit,
                )),
              ),
              'Chưa có người theo dõi.',
            ),
          ],
        ),
      ),
    );
  }

  Widget _list(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<ProfileModel>> state,
    VoidCallback retry,
    String emptyText,
  ) => state.when(
    loading: () => const Center(child: CircularProgressIndicator()),
    error: (error, _) => Center(
      child: TextButton(
        onPressed: retry,
        child: Text(
          error is FirebaseException && error.code == 'unauthenticated'
              ? 'Vui lòng đăng nhập để xem danh sách.'
              : error is FirebaseException && error.code == 'permission-denied'
              ? 'Chưa được cấp quyền xem danh sách. Thử lại'
              : 'Không tải được danh sách. Kiểm tra kết nối và thử lại',
        ),
      ),
    ),
    data: (users) => users.isEmpty
        ? Center(child: Text(emptyText))
        : RefreshIndicator(
            onRefresh: () async {
              retry();
            },
            child: ListView.builder(
              itemCount: users.length + (users.length >= _limit ? 1 : 0),
              itemBuilder: (context, index) {
                if (index == users.length) {
                  return TextButton(
                    onPressed: () => setState(() => _limit += 50),
                    child: const Text('Tải thêm'),
                  );
                }
                final saved = users[index];
                final user = saved is UnavailableFollowProfile
                    ? saved
                    : ref
                              .watch(userProfileStreamProvider(saved.userId))
                              .valueOrNull ??
                          saved;
                return ListTile(
                  leading: SafeAvatar(
                    imageUrl: user.avatarUrl,
                    name: user.fullname.isEmpty ? user.username : user.fullname,
                    radius: 22,
                  ),
                  title: Text(
                    user.fullname.isEmpty ? user.username : user.fullname,
                  ),
                  subtitle: user.username.isEmpty
                      ? Text(
                          saved is UnavailableFollowProfile &&
                                  saved.reason != 'missing'
                              ? 'Hồ sơ lỗi hoặc chưa được cấp quyền truy cập.'
                              : 'Hồ sơ đã bị xóa',
                        )
                      : Text('@${user.username}'),
                  trailing:
                      user is UnavailableFollowProfile &&
                          user.reason != 'missing'
                      ? TextButton(
                          onPressed: retry,
                          child: const Text('Thử lại'),
                        )
                      : user.username.isEmpty
                      ? null
                      : FollowButton(
                          targetUid: user.userId,
                          targetUsername: user.username,
                          compact: true,
                          width: 56,
                        ),
                  onTap: user is UnavailableFollowProfile
                      ? null
                      : () => context.push('/user/${user.userId}'),
                );
              },
            ),
          ),
  );
}
