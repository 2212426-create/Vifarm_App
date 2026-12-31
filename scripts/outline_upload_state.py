from pathlib import Path
p=Path('apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart')
s=p.read_text(encoding='utf-8').replace("import 'package:flutter_riverpod", "import 'dart:async';\nimport '../services/copyright_coordinator_service.dart';\nimport 'package:flutter_riverpod",1)
s=s.replace('enum UploadStatus { idle, uploading, saving, success, error }','enum UploadStatus { idle, preparing, uploading, saving, queued, analyzing, approved, copyrightRestricted, rejected, matchedPendingReview, noMatchPendingReview, success, error }')
s=s.replace('  final String? videoUrl;', '''  final String? videoUrl;
  final String? videoId;
  final String? jobId;
  final String? copyrightProtectionStatus;
  final int candidateCount;
  final int bytesSent;
  final int totalBytes;
  bool get isWaitingModeration => [UploadStatus.queued, UploadStatus.analyzing, UploadStatus.matchedPendingReview, UploadStatus.noMatchPendingReview].contains(status);
  String get simpleStatusLabel => switch (status) {
    UploadStatus.idle => '',
    UploadStatus.preparing || UploadStatus.saving => 'Đang chuẩn bị video',
    UploadStatus.uploading => 'Đang tải lên — $realUploadPercent%',
    UploadStatus.approved || UploadStatus.success => 'Đã đăng',
    UploadStatus.copyrightRestricted || UploadStatus.rejected => 'Video bị hạn chế công khai',
    UploadStatus.error => 'Tải lên thất bại — Thử lại',
    _ => 'Đã tải lên, đang xử lý',
  };
  factory UploadState.fromCoordinatorStatus(CoordinatorVideoStatus v) {
    final status = v.isWorkerError ? UploadStatus.error
      : v.moderationStatus == 'copyright_restricted' ? UploadStatus.copyrightRestricted
      : v.moderationStatus == 'rejected' ? UploadStatus.rejected
      : v.moderationStatus == 'approved' && v.isPublic ? UploadStatus.approved
      : v.isWaitingHumanReview ? (v.hasSimilarityMatch ? UploadStatus.matchedPendingReview : UploadStatus.noMatchPendingReview)
      : v.jobStatus == 'processing' || v.mediaState == 'analyzing' ? UploadStatus.analyzing : UploadStatus.queued;
    return UploadState(status: status, progress: 1, videoId: v.videoId, jobId: v.jobId, copyrightProtectionStatus: v.copyrightProtectionStatus, candidateCount: v.candidateCount, errorMessage: v.safeErrorMessage);
  }''')
s=s.replace('    UploadStatus.error => SimpleUploadStage.error,','    UploadStatus.error => SimpleUploadStage.error,\n    UploadStatus.approved => SimpleUploadStage.success,\n    _ => SimpleUploadStage.preparing,')
s=s.replace('  UploadState({','  const UploadState({',1).replace('    this.videoUrl,','    this.videoUrl,\n    this.videoId, this.jobId, this.copyrightProtectionStatus, this.candidateCount = 0, this.bytesSent = 0, this.totalBytes = 0,',1)
s=s.replace('      videoUrl: videoUrl ?? this.videoUrl,','      videoUrl: videoUrl ?? this.videoUrl,\n      videoId: videoId, jobId: jobId, copyrightProtectionStatus: copyrightProtectionStatus, candidateCount: candidateCount, bytesSent: bytesSent, totalBytes: totalBytes,')
start=s.index('  UploadNotifier(this._repository)')
end=s.index('  ///',start)
s=s[:start]+'''  final FirebaseCopyrightService? firebaseCopyright;
  final CopyrightCoordinatorService? coordinator;
  final String? coordinatorToken;
  final bool isLocalDemoMode;
  final Duration pollInterval, maxPollDuration;
  String? _retryVideoId;
  bool _disposed = false;
  UploadNotifier(this._repository, {this.firebaseCopyright, this.coordinator, this.coordinatorToken, this.isLocalDemoMode = false, this.pollInterval = const Duration(seconds: 2), this.maxPollDuration = const Duration(seconds: 45)})
    : super(const UploadState(status: UploadStatus.idle));
  @override
  void dispose() { _disposed = true; super.dispose(); }
  void _set(UploadState value) { if (!_disposed) state = value; }

'''+s[end:]
s=s.replace('    List<String>? taggedProductIds,','    List<String>? taggedProductIds,\n    int? durationSeconds, String? idempotentVideoId, bool waitForAnalysis = true,',1)
start=s.index('    state = UploadState(status: UploadStatus.uploading, progress: 0.0);')
end=s.index('\n  ///',start)
s=s[:start]+'''    final videoId = idempotentVideoId ?? _retryVideoId ?? '${authorId}_${DateTime.now().microsecondsSinceEpoch}';
    _retryVideoId = videoId;
    _set(UploadState(status: UploadStatus.preparing, videoId: videoId));
    void bytes(int sent, int total) => _set(UploadState(status: UploadStatus.uploading, videoId: videoId, bytesSent: sent, totalBytes: total, progress: total > 0 ? sent / total : 0));
    try {
      CoordinatorUploadCompleteResult result;
      if (isLocalDemoMode) {
        final api = coordinator;
        final token = coordinatorToken;
        if (api == null || token == null) throw StateError('Demo coordinator is not configured');
        final media = await api.uploadMediaStream(token: token, file: file, onBytesProgress: bytes);
        result = await api.completeUpload(token: token, videoId: videoId, storageObject: media.storageObject, objectGeneration: media.objectGeneration, title: description, description: description, hashtags: hashtags, topic: topic ?? 'farming_experience', isCopyrightProtected: isCopyrightProtected, expectedSha256: media.serverSha256, durationSeconds: durationSeconds);
      } else {
        final api = firebaseCopyright;
        if (api == null) throw StateError('Firebase upload service is not configured');
        result = await api.submitVideoForCopyrightAnalysis(file: file, videoId: videoId, authorId: authorId, username: username, title: description, description: description, hashtags: hashtags.toSet().toList(), isCopyrightProtected: isCopyrightProtected, onProgress: (p) {}, onBytesProgress: bytes, onFinalizingMetadata: () => _set(UploadState(status: UploadStatus.saving, videoId: videoId, progress: 1)), location: location, allowDownload: allowDownload, allowDuet: allowDuet, topic: topic, isSponsored: isSponsored, crop: crop, growthStage: growthStage, region: region, relatedJournalId: relatedJournalId, taggedProductIds: taggedProductIds, durationSeconds: durationSeconds);
      }
      _set(UploadState(status: UploadStatus.queued, progress: 1, videoId: videoId, jobId: result.jobId, copyrightProtectionStatus: result.copyrightProtectionStatus));
      _retryVideoId = null;
      if (!waitForAnalysis || _disposed) return true;
      if (!isLocalDemoMode) {
        try {
          await for (final v in firebaseCopyright!.watchVideoStatus(videoId).timeout(maxPollDuration)) {
            if (_disposed) break;
            _set(UploadState.fromCoordinatorStatus(v));
            if (v.isTerminal) break;
          }
        } on TimeoutException { /* Queue acknowledgement is not approval. */ }
      } else {
        final deadline = DateTime.now().add(maxPollDuration);
        while (!_disposed && DateTime.now().isBefore(deadline)) {
          try {
            final v = await coordinator!.getVideoStatus(token: coordinatorToken!, videoId: videoId);
            if (_disposed) break;
            _set(UploadState.fromCoordinatorStatus(v));
            if (v.isTerminal) break;
          } catch (_) { /* Bounded polling retries; never invent a decision. */ }
          await Future<void>.delayed(pollInterval);
        }
      }
      return true;
    } catch (_) {
      _set(UploadState(status: UploadStatus.error, videoId: videoId, errorMessage: 'Không thể tải video. Vui lòng thử lại.'));
      return false;
    }
  }
'''+s[end:]
s=s.replace('return UploadNotifier(ref.watch(uploadRepositoryProvider));','return UploadNotifier(ref.watch(uploadRepositoryProvider), firebaseCopyright: ref.watch(firebaseCopyrightServiceProvider));')
p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/lib/features/video_upload/layouts/video_description_screen.dart');s=p.read_text(encoding='utf-8').replace('file: widget.videoFile!,\n      description:', 'file: widget.videoFile!,\n      waitForAnalysis: false,\n      description:');p.write_text(s,encoding='utf-8')
