import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../../core/services/cloudinary_media_service.dart';
import '../../../core/theme/app_theme.dart';
import '../models/copyright_appeal_model.dart';
import '../providers/upload_provider.dart';
import '../services/copyright_coordinator_service.dart';
import '../services/firebase_copyright_service.dart';

/// Màn hình / Bottom Sheet chi tiết bản quyền video dành riêng cho chủ sở hữu (WP4).
/// Hiển thị: thumbnail an toàn, lý do hạn chế, thời điểm quyết định,
/// biểu mẫu `Gửi khiếu nại` + `Cung cấp bằng chứng quyền sử dụng`, và nút `Thay thế video`.
Future<void> showVideoCopyrightDetailSheet(
  BuildContext context, {
  required CoordinatorVideoStatus video,
  required String viewerUid,
  String viewerUsername = '',
  bool isLocalDemo = false,
  Future<XFile?> Function()? onPickReplacementVideo,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: const Color(0xFF14151A),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (_, scrollController) => VideoCopyrightDetailSheet(
        initialVideo: video,
        viewerUid: viewerUid,
        viewerUsername: viewerUsername,
        isLocalDemo: isLocalDemo,
        scrollController: scrollController,
        onPickReplacementVideo: onPickReplacementVideo,
      ),
    ),
  );
}

class VideoCopyrightDetailSheet extends ConsumerStatefulWidget {
  final CoordinatorVideoStatus initialVideo;
  final String viewerUid;
  final String viewerUsername;
  final bool isLocalDemo;
  final ScrollController? scrollController;
  final Future<XFile?> Function()? onPickReplacementVideo;

  const VideoCopyrightDetailSheet({
    super.key,
    required this.initialVideo,
    required this.viewerUid,
    this.viewerUsername = '',
    this.isLocalDemo = false,
    this.scrollController,
    this.onPickReplacementVideo,
  });

  @override
  ConsumerState<VideoCopyrightDetailSheet> createState() =>
      _VideoCopyrightDetailSheetState();
}

class _VideoCopyrightDetailSheetState
    extends ConsumerState<VideoCopyrightDetailSheet> {
  final TextEditingController _reasonController = TextEditingController();
  final TextEditingController _evidenceNoteController = TextEditingController();
  final TextEditingController _evidenceUrlController = TextEditingController();
  final ImagePicker _picker = ImagePicker();

  bool _showAppealForm = false;
  bool _submittingAppeal = false;
  bool _replacingVideo = false;
  double _replaceProgress = 0.0;
  int _replaceBytesSent = 0;
  int _replaceTotalBytes = 0;
  String? _actionFeedback;
  bool _actionError = false;
  Stream<CoordinatorVideoStatus>? _videoStatusStream;

  @override
  void initState() {
    super.initState();
    if (!widget.isLocalDemo) {
      _videoStatusStream = ref
          .read(firebaseCopyrightServiceProvider)
          .watchVideoStatus(widget.initialVideo.videoId);
    }
  }

  @override
  void dispose() {
    _reasonController.dispose();
    _evidenceNoteController.dispose();
    _evidenceUrlController.dispose();
    super.dispose();
  }

  String _formatTimestamp(int? ms) {
    if (ms == null || ms <= 0) return 'Chưa có thông tin';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms).toLocal();
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final yyyy = dt.year.toString();
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm/$yyyy $hh:$min';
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

  Future<void> _submitAppeal(CoordinatorVideoStatus video) async {
    if (widget.isLocalDemo) {
      setState(() {
        _actionError = true;
        _actionFeedback =
            'Tính năng gửi khiếu nại lên Firestore chỉ hoạt động trên phiên đăng nhập ViFarm chính thức.';
      });
      return;
    }

    final reason = _reasonController.text.trim();
    final evidenceNote = _evidenceNoteController.text.trim();
    final evidenceUrl = _evidenceUrlController.text.trim();

    if (reason.isEmpty) {
      setState(() {
        _actionError = true;
        _actionFeedback = 'Vui lòng nhập lý do khiếu nại.';
      });
      return;
    }
    if (evidenceNote.isEmpty && evidenceUrl.isEmpty) {
      setState(() {
        _actionError = true;
        _actionFeedback =
            'Vui lòng cung cấp bằng chứng quyền sử dụng (ghi chú hoặc đường dẫn tài liệu).';
      });
      return;
    }

    setState(() {
      _submittingAppeal = true;
      _actionFeedback = null;
      _actionError = false;
    });

    try {
      final fbService = ref.read(firebaseCopyrightServiceProvider);
      await fbService.submitCopyrightAppeal(
        videoId: video.videoId,
        authorId: widget.viewerUid,
        authorUsername: widget.viewerUsername.isNotEmpty
            ? widget.viewerUsername
            : widget.viewerUid,
        assetVersion: video.assetVersion,
        previousModerationStatus: video.moderationStatus,
        reason: reason,
        evidenceNote: evidenceNote,
        evidenceUrl: evidenceUrl,
      );

      if (!mounted) return;
      setState(() {
        _submittingAppeal = false;
        _showAppealForm = false;
        _actionError = false;
        _actionFeedback =
            'Đã gửi khiếu nại và bằng chứng quyền sử dụng. Kiểm duyệt viên sẽ xem xét sớm.';
      });
      _reasonController.clear();
      _evidenceNoteController.clear();
      _evidenceUrlController.clear();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _submittingAppeal = false;
        _actionError = true;
        _actionFeedback = 'Không thể gửi khiếu nại: $e';
      });
    }
  }

  Future<void> _replaceVideo(CoordinatorVideoStatus video) async {
    if (widget.isLocalDemo) {
      setState(() {
        _actionError = true;
        _actionFeedback =
            'Thay thế video trực tiếp lên Firestore chỉ hoạt động trên phiên đăng nhập ViFarm chính thức.';
      });
      return;
    }

    final picked = widget.onPickReplacementVideo != null
        ? await widget.onPickReplacementVideo!()
        : await _picker.pickVideo(
            source: ImageSource.gallery,
            maxDuration: const Duration(minutes: 5),
          );
    if (picked == null || !mounted) return;

    final fileLen = await picked.length();
    if (fileLen <= 0) {
      setState(() {
        _actionError = true;
        _actionFeedback = 'Tệp video mới rỗng, vui lòng chọn tệp hợp lệ.';
      });
      return;
    }
    if (fileLen > 100 * 1024 * 1024) {
      setState(() {
        _actionError = true;
        _actionFeedback =
            'Dung lượng video vượt quá 100MB. Vui lòng chọn tệp nhỏ hơn.';
      });
      return;
    }

    setState(() {
      _replacingVideo = true;
      _replaceProgress = 0.0;
      _replaceBytesSent = 0;
      _replaceTotalBytes = fileLen;
      _actionFeedback = null;
      _actionError = false;
    });

    try {
      final fbService = ref.read(firebaseCopyrightServiceProvider);
      final newVersion = await fbService.replaceRestrictedVideo(
        file: picked,
        videoId: video.videoId,
        authorId: widget.viewerUid,
        authorUsername: widget.viewerUsername.isNotEmpty
            ? widget.viewerUsername
            : widget.viewerUid,
        onBytesProgress: (sent, total) {
          if (!mounted) return;
          setState(() {
            _replaceBytesSent = sent;
            _replaceTotalBytes = total;
            _replaceProgress = total > 0 ? (sent / total).clamp(0.0, 1.0) : 0.0;
          });
        },
        onProgress: (p) {
          if (!mounted) return;
          setState(() {
            _replaceProgress = p.clamp(0.0, 1.0);
          });
        },
      );

      if (!mounted) return;
      setState(() {
        _replacingVideo = false;
        _actionError = false;
        _actionFeedback =
            'Đã tải lên video thay thế (phiên bản $newVersion). Hệ thống đang xử lý lại.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _replacingVideo = false;
        _actionError = true;
        _actionFeedback = 'Thay thế video thất bại: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOwner =
        widget.viewerUid.isNotEmpty &&
        widget.viewerUid == widget.initialVideo.authorId;

    if (!isOwner) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Bạn không có quyền xem thông tin riêng tư của video này.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70),
          ),
        ),
      );
    }

    final FirebaseCopyrightService? fbService = widget.isLocalDemo
        ? null
        : ref.watch(firebaseCopyrightServiceProvider);

    return StreamBuilder<CoordinatorVideoStatus>(
      stream: _videoStatusStream,
      initialData: widget.initialVideo,
      builder: (context, videoSnap) {
        if (videoSnap.hasError) {
          return const Center(
            child: Text(
              'Không thể tải trạng thái video. Vui lòng đóng và thử lại.',
              style: TextStyle(color: Colors.white),
            ),
          );
        }
        final video = videoSnap.data ?? widget.initialVideo;
        final color = _statusColor(video);
        final rawThumb = video.thumbnailUrl ?? '';
        final safeThumbUrl = rawThumb.isNotEmpty
            ? rawThumb
            : CloudinaryMediaUrlBuilder.buildThumbnailUrl(
                video.ownerVideoUri ?? '',
              );
        final decisionTs = video.effectiveDecisionTimestampMs;
        final restrictionReason = video.effectiveRestrictionReason;
        final canAppeal =
            video.isRestrictedOrRejected && !video.isAppealPending;
        final canReplace = video.isRestrictedOrRejected || video.isWorkerError;
        final replacePercent = _replaceTotalBytes > 0
            ? ((_replaceBytesSent / _replaceTotalBytes) * 100).round().clamp(
                0,
                100,
              )
            : (_replaceProgress * 100).round().clamp(0, 100);

        return SafeArea(
          top: false,
          child: ListView(
            controller: widget.scrollController,
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              24 + MediaQuery.of(context).viewInsets.bottom,
            ),
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 16),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Chi tiết bản quyền video',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white70),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Thumbnail an toàn cho chủ sở hữu + Tiêu đề + Trạng thái
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      width: 86,
                      height: 120,
                      color: Colors.white10,
                      child: safeThumbUrl.isNotEmpty
                          ? CachedNetworkImage(
                              imageUrl: safeThumbUrl,
                              fit: BoxFit.cover,
                              placeholder: (_, __) => const Center(
                                child: Icon(
                                  Icons.video_library_outlined,
                                  color: Colors.white30,
                                ),
                              ),
                              errorWidget: (_, __, ___) => const Center(
                                child: Icon(
                                  Icons.videocam_outlined,
                                  color: Colors.white38,
                                ),
                              ),
                            )
                          : const Center(
                              child: Icon(
                                Icons.videocam_outlined,
                                color: Colors.white38,
                                size: 32,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          video.title.isNotEmpty
                              ? video.title
                              : (video.description.isNotEmpty
                                    ? video.description
                                    : 'Video của tôi'),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: color.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: color.withValues(alpha: 0.45),
                            ),
                          ),
                          child: Text(
                            video.creatorStatusLabel,
                            style: TextStyle(
                              color: color,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Phiên bản video: v${video.assetVersion}',
                          style: const TextStyle(
                            color: Colors.white54,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Lý do hạn chế & Thời điểm quyết định
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.05),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Thông tin quyết định',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      restrictionReason != null && restrictionReason.isNotEmpty
                          ? 'Lý do: $restrictionReason'
                          : video.creatorExplanation,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 13,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        const Icon(
                          Icons.schedule,
                          size: 15,
                          color: Colors.white54,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${video.moderationStatus == 'pending_review' ? 'Cập nhật' : 'Thời điểm quyết định'}: ${_formatTimestamp(decisionTs)}',
                          style: const TextStyle(
                            color: Colors.white60,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                    if (video.copyrightExemptionNote != null &&
                        video.copyrightExemptionNote!.trim().isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Ghi chú miễn trừ: ${video.copyrightExemptionNote}',
                        style: const TextStyle(
                          color: Colors.greenAccent,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // Đơn khiếu nại mới nhất từ Firestore `copyright_appeals`
              if (fbService != null)
                StreamBuilder<CopyrightAppealModel?>(
                  stream: fbService.watchLatestAppeal(
                    videoId: video.videoId,
                    authorId: widget.viewerUid,
                  ),
                  builder: (context, appealSnap) {
                    final appeal = appealSnap.data;
                    if (appeal == null) return const SizedBox.shrink();
                    return Container(
                      margin: const EdgeInsets.only(bottom: 14),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.amber.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.amber.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            appeal.displayStatusLabel,
                            style: const TextStyle(
                              color: Colors.amberAccent,
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Lý do đã gửi: ${appeal.reason}',
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 12.5,
                            ),
                          ),
                          if (appeal.evidenceNote.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Bằng chứng: ${appeal.evidenceNote}',
                              style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (appeal.evidenceUrl.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Liên kết bằng chứng: ${appeal.evidenceUrl}',
                              style: const TextStyle(
                                color: Colors.lightBlueAccent,
                                fontSize: 12,
                              ),
                            ),
                          ],
                          if (appeal.decisionReason != null &&
                              appeal.decisionReason!.trim().isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              'Phản hồi kiểm duyệt: ${appeal.decisionReason}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),

              if (_actionFeedback != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:
                        (_actionError ? Colors.redAccent : Colors.greenAccent)
                            .withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: _actionError
                          ? Colors.redAccent
                          : Colors.greenAccent,
                    ),
                  ),
                  child: Text(
                    _actionFeedback!,
                    style: const TextStyle(color: Colors.white, fontSize: 12.5),
                  ),
                ),

              // Tiến trình thay thế video
              if (_replacingVideo) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Đang tải lên — $replacePercent%',
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: _replaceProgress,
                        color: AppTheme.primaryColor,
                        backgroundColor: Colors.white12,
                      ),
                    ],
                  ),
                ),
              ],

              // Biểu mẫu Gửi khiếu nại + Bằng chứng quyền sử dụng
              if (_showAppealForm && canAppeal) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 14),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.05),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Đơn khiếu nại bản quyền',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _reasonController,
                        maxLines: 3,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        decoration: InputDecoration(
                          labelText: 'Lý do khiếu nại',
                          hintText:
                              'Giải thích lý do bạn có quyền đăng tải nội dung này...',
                          labelStyle: const TextStyle(color: Colors.white70),
                          floatingLabelStyle:
                              const TextStyle(color: Colors.white),
                          hintStyle: const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.08),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Colors.white24),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Colors.white24),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: AppTheme.primaryColor,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _evidenceNoteController,
                        maxLines: 2,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        decoration: InputDecoration(
                          labelText: 'Cung cấp bằng chứng quyền sử dụng',
                          hintText:
                              'Mô tả nguồn gốc quay dựng hoặc giấy phép sử dụng...',
                          labelStyle: const TextStyle(color: Colors.white70),
                          floatingLabelStyle:
                              const TextStyle(color: Colors.white),
                          hintStyle: const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.08),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Colors.white24),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Colors.white24),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: AppTheme.primaryColor,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _evidenceUrlController,
                        style: const TextStyle(color: Colors.white, fontSize: 13.5),
                        decoration: InputDecoration(
                          labelText: 'Đường dẫn bằng chứng (không bắt buộc)',
                          hintText: 'https://...',
                          labelStyle: const TextStyle(color: Colors.white70),
                          floatingLabelStyle:
                              const TextStyle(color: Colors.white),
                          hintStyle: const TextStyle(color: Colors.white38),
                          filled: true,
                          fillColor: Colors.white.withValues(alpha: 0.08),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Colors.white24),
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(color: Colors.white24),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                            borderSide: const BorderSide(
                              color: AppTheme.primaryColor,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          TextButton(
                            onPressed: _submittingAppeal
                                ? null
                                : () => setState(() => _showAppealForm = false),
                            style: TextButton.styleFrom(
                              foregroundColor: Colors.white70,
                              minimumSize: const Size(0, 46),
                            ),
                            child: const Text('Hủy'),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: _submittingAppeal
                                  ? null
                                  : () => _submitAppeal(video),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryColor,
                                foregroundColor: Colors.white,
                                minimumSize: const Size(0, 46),
                              ),
                              child: _submittingAppeal
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Text('Gửi đơn khiếu nại'),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],

              // Các nút hành động chính (Gửi khiếu nại & Thay thế video)
              if (canAppeal && !_showAppealForm)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ElevatedButton.icon(
                    onPressed: _replacingVideo
                        ? null
                        : () => setState(() => _showAppealForm = true),
                    icon: const Icon(Icons.gavel_rounded),
                    label: const Text('Gửi khiếu nại'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryColor,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),

              if (canReplace)
                OutlinedButton.icon(
                  onPressed: (_replacingVideo || _submittingAppeal)
                      ? null
                      : () => _replaceVideo(video),
                  icon: const Icon(Icons.video_file_outlined),
                  label: const Text('Thay thế video'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white24),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
