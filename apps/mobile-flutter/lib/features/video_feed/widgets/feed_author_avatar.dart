import 'package:toptop_flutter/core/router/auth_navigation.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/app_colors.dart';
import '../../../shared/widgets/safe_image.dart';
import '../../auth/providers/auth_provider.dart';
import '../../profile/providers/profile_provider.dart';

/// Fixed 70px footprint replaces the previous avatar + 20px gap. The ring never
/// moves the Like/Comment/Share column; profile and follow have separate hit targets.
class FeedAuthorAvatar extends ConsumerStatefulWidget {
  final String authorId;
  const FeedAuthorAvatar({super.key, required this.authorId});
  @override
  ConsumerState<FeedAuthorAvatar> createState() => _FeedAuthorAvatarState();
}

class _FeedAuthorAvatarState extends ConsumerState<FeedAuthorAvatar> {
  bool _busy = false;
  bool? _optimistic;
  int _generation = 0;
  @override
  void didUpdateWidget(covariant FeedAuthorAvatar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.authorId != widget.authorId) {
      _generation++;
      _optimistic = null;
      _busy = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider);
    ref.listen(currentUserProvider, (previous, next) {
      if (previous?.uid != next?.uid) {
        _generation++;
        setState(() {
          _busy = false;
          _optimistic = null;
        });
      }
    });
    final profile = ref
        .watch(userProfileStreamProvider(widget.authorId))
        .valueOrNull;
    final ids = (currentUid: user?.uid ?? '', targetUid: widget.authorId);
    final status = ref.watch(relationshipStatusProvider(ids));
    ref.listen(relationshipStatusProvider(ids), (_, next) {
      if (_optimistic != null && next.valueOrNull == _optimistic && mounted) {
        setState(() => _optimistic = null);
      }
    });
    final following = _optimistic ?? status.valueOrNull ?? false;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final duration = Duration(milliseconds: reduced ? 0 : 250);
    void openProfile() {
      if (widget.authorId.isNotEmpty) {
        context.push(
          user?.uid == widget.authorId
              ? '/profile'
              : '/user/${Uri.encodeComponent(widget.authorId)}',
        );
      }
    }

    return SizedBox(
      width: 58,
      height: 70,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned(
            top: 0,
            left: 0,
            width: 58,
            height: 58,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: openProfile,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  if (status.hasValue || _optimistic != null)
                    TweenAnimationBuilder<double>(
                      key: ValueKey('follow-ring-${widget.authorId}'),
                      tween: Tween(
                        begin: following ? 1 : 0,
                        end: following ? 1 : 0,
                      ),
                      duration: duration,
                      builder: (context, progress, child) => CustomPaint(
                        key: const ValueKey('feed-follow-ring'),
                        size: const Size(58, 58),
                        painter: FollowRingPainter(progress, AppColors.primary),
                      ),
                    ),
                  SafeImage(
                    imageUrl: profile?.avatarUrl,
                    width: 50,
                    height: 50,
                    borderRadius: BorderRadius.circular(25),
                    placeholderIcon: Icons.person,
                  ),
                ],
              ),
            ),
          ),
          if (user?.uid != widget.authorId)
            Positioned(
              top: 30,
              left: 9,
              width: 40,
              height: 40,
              child: AbsorbPointer(
                absorbing: _busy,
                child: IgnorePointer(
                  ignoring: following,
                  child: AnimatedOpacity(
                    opacity: following ? 0 : 1,
                    duration: duration,
                    child: AnimatedScale(
                      scale: following
                          ? 0.2
                          : _busy
                          ? 0.88
                          : 1,
                      duration: duration,
                      child: Semantics(
                        button: true,
                        label: 'Theo dõi tác giả',
                        child: GestureDetector(
                          key: const ValueKey('feed-follow-plus'),
                          behavior: HitTestBehavior.opaque,
                          onTap: status.isLoading || status.hasError
                              ? null
                              : () async {
                                  if (user == null) {
                                    requestAuthentication(context);
                                    return;
                                  }
                                  if (_busy) return;
                                  final author = widget.authorId;
                                  final generation = ++_generation;
                                  final messenger = ScaffoldMessenger.of(
                                    context,
                                  );
                                  bool currentAction() =>
                                      mounted &&
                                      generation == _generation &&
                                      widget.authorId == author &&
                                      ref.read(currentUserProvider)?.uid ==
                                          user.uid;
                                  setState(() {
                                    _busy = true;
                                    _optimistic = true;
                                  });
                                  if (!reduced) HapticFeedback.selectionClick();
                                  try {
                                    final changed = await ref
                                        .read(profileRepositoryProvider)
                                        .followUser(
                                          currentUid: user.uid,
                                          targetUid: author,
                                          currentUsername:
                                              ref
                                                  .read(
                                                    currentUserProfileProvider,
                                                  )
                                                  .valueOrNull
                                                  ?.username ??
                                              '',
                                        );
                                    if (!changed && currentAction()) {
                                      setState(() => _optimistic = null);
                                    }
                                  } catch (_) {
                                    if (currentAction()) {
                                      setState(() => _optimistic = null);
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Chưa theo dõi được. Vui lòng thử lại.',
                                          ),
                                        ),
                                      );
                                    }
                                  } finally {
                                    if (currentAction()) {
                                      setState(() => _busy = false);
                                    }
                                  }
                                },
                          child: Center(
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: AppColors.primary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white,
                                  width: 1.5,
                                ),
                              ),
                              child: const Icon(
                                Icons.add,
                                color: Colors.white,
                                size: 17,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class FollowRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  FollowRingPainter(this.progress, this.color);
  @override
  void paint(Canvas canvas, Size size) {
    if (progress <= 0) return;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: size.center(Offset.zero), radius: 27.5),
      -math.pi / 2,
      math.pi * 2 * progress,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant FollowRingPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
