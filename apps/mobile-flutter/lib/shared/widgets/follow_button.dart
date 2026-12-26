import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../features/auth/providers/auth_provider.dart';
import '../../features/profile/providers/profile_provider.dart';

class FollowButton extends ConsumerStatefulWidget {
  final String targetUid;
  final String targetUsername;
  final double height;
  final double? width;
  final bool compact;
  final VoidCallback? onFollowSuccess;
  const FollowButton({
    super.key,
    required this.targetUid,
    required this.targetUsername,
    this.height = 40,
    this.width,
    this.compact = false,
    this.onFollowSuccess,
  });
  @override
  ConsumerState<FollowButton> createState() => _FollowButtonState();
}

class _FollowButtonState extends ConsumerState<FollowButton> {
  bool _processing = false;
  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    if (user == null ||
        widget.targetUid.isEmpty ||
        user.uid == widget.targetUid) {
      return const SizedBox.shrink();
    }
    final ids = (currentUid: user.uid, targetUid: widget.targetUid);
    final status = ref.watch(relationshipStatusProvider(ids));
    final following = status.valueOrNull ?? false;
    final cs = Theme.of(context).colorScheme;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = Duration(milliseconds: reduced ? 0 : 200);
    return AnimatedScale(
      scale: _processing && !reduced ? 0.96 : 1,
      duration: duration,
      child: SizedBox(
        height: widget.height,
        width: widget.width,
        child: FilledButton(
          style: FilledButton.styleFrom(
            animationDuration: duration,
            backgroundColor: following ? cs.secondaryContainer : cs.primary,
            foregroundColor: following ? cs.onSecondaryContainer : cs.onPrimary,
            padding: EdgeInsets.symmetric(horizontal: widget.compact ? 8 : 12),
          ),
          onPressed: _processing || status.isLoading || status.hasError
              ? null
              : () async {
                  setState(() => _processing = true);
                  if (!reduced) HapticFeedback.selectionClick();
                  final repo = ref.read(profileRepositoryProvider);
                  try {
                    final changed = following
                        ? await repo.unfollowUser(
                            currentUid: user.uid,
                            targetUid: widget.targetUid,
                          )
                        : await repo.followUser(
                            currentUid: user.uid,
                            targetUid: widget.targetUid,
                            currentUsername:
                                ref
                                    .read(currentUserProfileProvider)
                                    .valueOrNull
                                    ?.username ??
                                '',
                          );
                    if (changed) {
                      ref.invalidate(followersFutureProvider(widget.targetUid));
                      ref.invalidate(followingFutureProvider(user.uid));
                      if (!following) widget.onFollowSuccess?.call();
                    }
                  } catch (_) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Không thể cập nhật theo dõi. Vui lòng thử lại.',
                          ),
                        ),
                      );
                    }
                  } finally {
                    if (mounted) setState(() => _processing = false);
                  }
                },
          child: AnimatedSwitcher(
            duration: duration,
            child: _processing
                ? SizedBox(
                    key: const ValueKey('pending'),
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: cs.onSurface,
                    ),
                  )
                : Row(
                    key: ValueKey(following),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(following ? Icons.check : Icons.add, size: 16),
                      if (!widget.compact) ...[
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            following ? 'Đang theo dõi' : 'Theo dõi',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}
