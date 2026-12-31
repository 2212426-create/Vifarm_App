import '../repositories/video_journal_commit.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../../products/models/product_model.dart';
import '../services/gemini_service.dart';
import '../../../core/utils/text_utils.dart';
import '../../video_feed/providers/video_provider.dart';
import '../../../core/providers/firebase_providers.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:video_player/video_player.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/media/platform_media.dart';
import '../../auth/providers/auth_provider.dart';
import '../../store/models/store_model.dart';
import '../../store/repositories/store_repository.dart';
import '../providers/upload_provider.dart';

/// Màn hình thêm mô tả video, chọn chủ đề nông nghiệp và thực hiện tải lên
class VideoDescriptionScreen extends ConsumerStatefulWidget {
  final XFile? videoFile;
  final String? videoId; // Truyền vào nếu ở chế độ chỉnh sửa (Edit Mode)

  const VideoDescriptionScreen({super.key, this.videoFile, this.videoId});

  @override
  ConsumerState<VideoDescriptionScreen> createState() =>
      _VideoDescriptionScreenState();
}

class _VideoDescriptionScreenState
    extends ConsumerState<VideoDescriptionScreen> {
  final TextEditingController _descController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  // Chủ đề video & Khai báo quảng cáo
  String?
  _selectedTopic; // 'farming_experience' | 'garden_tour' | 'product_intro' | 'farmer_story' | 'other'
  bool _isSponsored = false;

  // Controllers cho các trường thông tin ngữ cảnh theo chủ đề
  final TextEditingController _cropController = TextEditingController();
  final TextEditingController _growthStageController = TextEditingController();
  final TextEditingController _regionController = TextEditingController();
  final TextEditingController _journalIdController = TextEditingController();
  final TextEditingController _productIdController = TextEditingController();

  VideoPlayerController? _videoPlayerController;
  bool _isEditMode = false;
  bool _isAiLoading = false;
  String _previewUrl = '';
  Map<String, dynamic>? _editBaseline;
  int? _editVersion;
  String? _editLoadError;

  // Trạng thái bảo mật và chiến dịch Đà Lạt
  bool _allowDownload = true;
  bool _isCopyrightProtected = true; // Tự động bảo vệ bản quyền AI
  bool _isDalatCampaign = false;

  @override
  void initState() {
    super.initState();
    _isEditMode = widget.videoId != null && widget.videoId!.isNotEmpty;

    if (_isEditMode) {
      _loadVideoDetails();
    } else if (widget.videoFile != null) {
      _initLocalVideoPlayer();
    }
  }

  @override
  void dispose() {
    _descController.dispose();
    _focusNode.dispose();
    _cropController.dispose();
    _growthStageController.dispose();
    _regionController.dispose();
    _journalIdController.dispose();
    _productIdController.dispose();
    _videoPlayerController?.dispose();
    super.dispose();
  }

  /// Tải thông tin video cũ khi ở chế độ Edit
  Future<void> _loadVideoDetails() async {
    final uid = ref.read(currentUserProvider)?.uid;
    if (mounted) setState(() => _editLoadError = null);
    try {
      if (uid == null) throw StateError('Cần đăng nhập.');
      final firestore = ref.read(firestoreProvider);
      final doc = await firestore
          .collection('videos')
          .doc(widget.videoId)
          .get(const GetOptions(source: Source.server))
          .timeout(const Duration(seconds: 15));
      if (!mounted || ref.read(currentUserProvider)?.uid != uid) return;
      final data = doc.data();
      if (data == null || data['authorId'] != uid)
        throw StateError(
          'Video không còn tồn tại hoặc bạn không có quyền sửa.',
        );
      final version = (data['assetVersion'] as num?)?.toInt() ?? 1;
      if (version < 1) throw StateError('Phiên bản video không hợp lệ.');
      setState(() {
        _editBaseline = {
          for (final key in [
            'description',
            'taggedProductIds',
            'hashtags',
            'topic',
            'isSponsored',
            'crop',
            'growthStage',
            'region',
            'relatedJournalId',
          ])
            key: data[key],
        };
        _editVersion = version;
        _descController.text = data['description'] as String? ?? '';
        _selectedTopic = data['topic'] as String?;
        _productIdController.text = (data['taggedProductIds'] as List? ?? [])
            .join(',');
        _isSponsored = data['isSponsored'] as bool? ?? false;
        _cropController.text = data['crop'] as String? ?? '';
        _growthStageController.text = data['growthStage'] as String? ?? '';
        _regionController.text = data['region'] as String? ?? '';
        _journalIdController.text = data['relatedJournalId'] as String? ?? '';
        final uri = data['videoUri'] as String? ?? '';
        _previewUrl = uri.isEmpty
            ? ''
            : uri
                  .replaceAll('.mp4', '.jpg')
                  .replaceAll('/upload/', '/upload/so_0/');
      });
    } catch (_) {
      if (mounted && ref.read(currentUserProvider)?.uid == uid)
        setState(
          () => _editLoadError =
              'Chưa tải được thông tin video. Kiểm tra quyền truy cập và thử lại.',
        );
    }
  }

  /// Khởi chạy trình xem trước video cục bộ
  Future<void> _initLocalVideoPlayer() async {
    final file = widget.videoFile;
    if (file == null) return;

    try {
      _videoPlayerController = await PlatformMedia.createVideoPreview(file);
      await _videoPlayerController!.initialize();
      await _videoPlayerController!.setLooping(true);
      await _videoPlayerController!.setVolume(0.0);
      await _videoPlayerController!.play();
      if (mounted) setState(() {});
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Không thể xem trước video: $error')),
        );
      }
    }
  }

  /// Thêm ký tự `#` hoặc ` #` vào vị trí con trỏ trong ô nhập
  void _insertHashtagSymbol() {
    final text = _descController.text;
    final selection = _descController.selection;
    final cursor = selection.start;

    String hashtag = '#';
    if (cursor > 0 && text[cursor - 1] != ' ') {
      hashtag = ' #';
    }

    final newText = text.replaceRange(
      selection.start == -1 ? text.length : selection.start,
      selection.end == -1 ? text.length : selection.end,
      hashtag,
    );

    _descController.value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(
        offset:
            (selection.start == -1 ? text.length : selection.start) +
            hashtag.length,
      ),
    );
    _focusNode.requestFocus();
  }

  /// Gọi Gemini AI gợi ý hashtag dựa trên mô tả hoặc hình ảnh bìa
  Future<void> _suggestHashtags() async {
    if (_isAiLoading) return;
    setState(() => _isAiLoading = true);
    try {
      final gemini = ref.read(geminiServiceProvider);
      SemanticVideoAnalysis analysis;
      if (widget.videoFile != null) {
        analysis = await gemini.analyzeVideo(
          widget.videoFile!,
          description: _descController.text.trim(),
        );
      } else if (_isEditMode && _previewUrl.isNotEmpty) {
        final response = await http
            .get(Uri.parse(_previewUrl))
            .timeout(const Duration(seconds: 8));
        if (response.statusCode != 200)
          throw StateError('Không thể tải ảnh bìa để gợi ý.');
        analysis = await gemini.analyze(
          response.bodyBytes,
          'image/jpeg',
          description: _descController.text.trim(),
        );
      } else {
        throw StateError(
          'Chọn video trước khi yêu cầu phân tích. Bạn có thể nhập hashtag thủ công.',
        );
      }
      if (!mounted) return;
      final selected = analysis.hashtags.toSet();
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => StatefulBuilder(
          builder: (context, change) => AlertDialog(
            title: Text(
              analysis.source == 'video'
                  ? 'Gợi ý từ video đã chọn'
                  : 'Gợi ý từ ảnh bìa',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(analysis.summary),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 6,
                    children: analysis.hashtags
                        .map(
                          (tag) => FilterChip(
                            label: Text(tag),
                            selected: selected.contains(tag),
                            onSelected: (value) => change(() {
                              value ? selected.add(tag) : selected.remove(tag);
                            }),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 8),
                  const Text('Gợi ý ngữ nghĩa, không phải kết luận bản quyền.'),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('Bỏ qua'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text('Dùng hashtag đã chọn'),
              ),
            ],
          ),
        ),
      );
      if (confirmed == true && mounted && selected.isNotEmpty) {
        _descController.text =
            '${_descController.text.trim()} ${selected.join(' ')}'.trim();
        _descController.selection = TextSelection.collapsed(
          offset: _descController.text.length,
        );
      }
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is StateError
                  ? e.message.toString()
                  : 'Chưa thể gợi ý AI. Hãy nhập hashtag thủ công.',
            ),
          ),
        );
    } finally {
      if (mounted) setState(() => _isAiLoading = false);
    }
  }

  Future<void> _pickProducts(StoreModel store) async {
    final selected = _productIdController.text
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toSet();
    final future = ref
        .read(firestoreProvider)
        .collection('products')
        .where('sellerId', isEqualTo: store.ownerId)
        .where('status', isEqualTo: 'active')
        .where('moderationStatus', isEqualTo: 'approved')
        .limit(50)
        .get();
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (context, change) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .75,
            child: Column(
              children: [
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('Chọn sản phẩm từ gian hàng của bạn (tối đa 5)'),
                ),
                Expanded(
                  child: FutureBuilder(
                    future: future,
                    builder: (context, snapshot) {
                      if (snapshot.hasError)
                        return const Center(
                          child: Text(
                            'Không thể tải sản phẩm. Vui lòng thử lại.',
                          ),
                        );
                      if (!snapshot.hasData)
                        return const Center(child: CircularProgressIndicator());
                      final products = snapshot.data!.docs
                          .map((d) => ProductModel.fromMap(d.data(), d.id))
                          .where((p) => p.storeId == store.storeId)
                          .toList();
                      if (products.isEmpty)
                        return const Center(
                          child: Text(
                            'Chưa có sản phẩm đang bán đã được duyệt.',
                          ),
                        );
                      return ListView(
                        children: products
                            .map(
                              (product) => CheckboxListTile(
                                value: selected.contains(product.id),
                                secondary: product.images.isEmpty
                                    ? const Icon(Icons.shopping_basket)
                                    : CachedNetworkImage(
                                        imageUrl: product.images.first,
                                        width: 48,
                                        height: 48,
                                        fit: BoxFit.cover,
                                      ),
                                title: Text(product.name),
                                subtitle: Text(
                                  product.saleType == 'quote_required'
                                      ? 'Liên hệ báo giá'
                                      : '${product.listedPrice} đ/${product.unit}',
                                ),
                                onChanged: (value) => change(() {
                                  if (value == true && selected.length < 5) {
                                    selected.add(product.id);
                                  } else if (value == false) {
                                    selected.remove(product.id);
                                  }
                                }),
                              ),
                            )
                            .toList(),
                      );
                    },
                  ),
                ),
                FilledButton(
                  onPressed: () => Navigator.pop(sheet, true),
                  child: const Text('Gắn sản phẩm đã chọn'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (confirmed == true && mounted)
      setState(() => _productIdController.text = selected.join(','));
  }

  Future<void> _handleUpdate() async {
    if (_isAiLoading || _editBaseline == null) return;
    final description = _descController.text.trim();

    final Set<String> hashtagsSet = {};
    final matches = RegExp(
      r'#([A-Za-z0-9_\u00C0-\u1EF9-]+)',
    ).allMatches(description);
    for (final m in matches) {
      final tagText = m.group(1);
      if (tagText != null) {
        final rawTag = tagText.toLowerCase().trim();
        final normTag = TextUtils.normalizeHashtag(tagText);
        hashtagsSet.add(rawTag);
        if (normTag.isNotEmpty) hashtagsSet.add(normTag);
      }
    }
    final List<String> hashtagsList = hashtagsSet.toList();

    final firestore = ref.read(firestoreProvider);
    final user = ref.read(currentUserProvider);

    if (user == null) return;

    setState(() {
      _isAiLoading = true;
    });

    try {
      final updates = <String, dynamic>{
        'description': description,
        'taggedProductIds': _productIdController.text
            .split(',')
            .map((s) => s.trim())
            .where((s) => s.isNotEmpty)
            .toList(),
        'hashtags': hashtagsList,
        'topic': _selectedTopic,
        'isSponsored': _isSponsored,
        'crop': _cropController.text.trim().isNotEmpty
            ? _cropController.text.trim()
            : null,
        'growthStage': _growthStageController.text.trim().isNotEmpty
            ? _growthStageController.text.trim()
            : null,
        'region': _regionController.text.trim().isNotEmpty
            ? _regionController.text.trim()
            : null,
        'relatedJournalId': _journalIdController.text.trim().isNotEmpty
            ? _journalIdController.text.trim()
            : null,
      };

      await commitVideoWithJournal(
        firestore: firestore,
        videoId: widget.videoId!,
        authorId: user.uid,
        data: updates,
        expectedMetadata: _editBaseline,
        expectedAssetVersion: _editVersion,
      );
      if (mounted && ref.read(currentUserProvider)?.uid == user.uid) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cập nhật thông tin video thành công!')),
        );
        context.pop();
      }
    } catch (e) {
      if (mounted && ref.read(currentUserProvider)?.uid == user.uid) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Lỗi cập nhật: $e')));
      }
    } finally {
      if (mounted && ref.read(currentUserProvider)?.uid == user.uid) {
        setState(() {
          _isAiLoading = false;
        });
      }
    }
  }

  /// Xử lý đăng tải video mới
  Future<void> _handlePublish() async {
    if (widget.videoFile == null) return;

    final user = ref.read(currentUserProvider);
    final userProfile = ref.read(currentUserProfileProvider).valueOrNull;

    if (user == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Vui lòng đăng nhập để đăng video!')),
      );
      return;
    }

    final description = _descController.text.trim();

    final Set<String> hashtagsSet = {};
    final matches = RegExp(
      r'#([A-Za-z0-9_\u00C0-\u1EF9-]+)',
    ).allMatches(description);
    for (final m in matches) {
      final tagText = m.group(1);
      if (tagText != null) {
        hashtagsSet.add(tagText.toLowerCase().trim());
      }
    }
    final List<String> hashtagsList = hashtagsSet.toList();

    final myUsername =
        userProfile?.username ?? user.email?.split('@')[0] ?? 'user';

    final uploadNotifier = ref.read(uploadStateProvider.notifier);

    _showUploadProgressDialog();

    final success = await uploadNotifier.uploadAndSaveVideo(
      file: widget.videoFile!,
      waitForAnalysis: false,
      description: description,
      authorId: user.uid,
      username: myUsername,
      hashtags: hashtagsList,
      location:
          _selectedTopic == 'garden_tour' &&
              _regionController.text.trim().isNotEmpty
          ? _regionController.text.trim()
          : (_isDalatCampaign ? 'Da Lat' : null),
      allowDownload: _allowDownload,
      allowDuet: true,
      isCopyrightProtected: _isCopyrightProtected,
      topic: _selectedTopic,
      isSponsored: _isSponsored,
      crop: _cropController.text.trim().isNotEmpty
          ? _cropController.text.trim()
          : null,
      growthStage: _growthStageController.text.trim().isNotEmpty
          ? _growthStageController.text.trim()
          : null,
      region: _regionController.text.trim().isNotEmpty
          ? _regionController.text.trim()
          : null,
      relatedJournalId: _journalIdController.text.trim().isNotEmpty
          ? _journalIdController.text.trim()
          : null,
      taggedProductIds: _productIdController.text.trim().isNotEmpty
          ? _productIdController.text
                .split(',')
                .map((id) => id.trim())
                .where((id) => id.isNotEmpty)
                .toSet()
                .toList()
          : const [],
    );

    if (mounted) {
      Navigator.pop(context);
    }

    if (success) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Video đã tải lên, đang chờ kiểm duyệt.'),
          ),
        );
        uploadNotifier.reset();
        ref.invalidate(videoFeedProvider);
        ref.invalidate(lamDongVideoFeedProvider);
        ref.invalidate(followingVideoFeedProvider);
        context.go('/home');
      }
    } else {
      final err = ref.read(uploadStateProvider).errorMessage;
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Đăng video thất bại: $err')));
      }
    }
  }

  void _showUploadProgressDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) {
        return Consumer(
          builder: (context, ref, _) {
            final uploadState = ref.watch(uploadStateProvider);
            final percent = (uploadState.progress * 100).toInt();

            String statusText = 'Đang chuẩn bị...';
            if (uploadState.status == UploadStatus.uploading) {
              statusText = 'Đang tải video lên: $percent%';
            } else if (uploadState.status == UploadStatus.saving) {
              statusText = 'Đang lưu dữ liệu video...';
            }

            final isDark = Theme.of(context).brightness == Brightness.dark;
            final dialogBg = isDark ? const Color(0xFF1D1D1F) : Colors.white;
            final dialogTextColor = isDark
                ? Colors.white
                : AppColors.lightTextPrimary;

            return PopScope(
              canPop: false,
              child: AlertDialog(
                backgroundColor: dialogBg,
                content: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(
                      color: AppTheme.primaryColor,
                    ),
                    const SizedBox(height: 20),
                    Text(
                      statusText,
                      style: TextStyle(color: dialogTextColor, fontSize: 14),
                    ),
                    const SizedBox(height: 10),
                    if (uploadState.status == UploadStatus.uploading)
                      LinearProgressIndicator(
                        value: uploadState.progress,
                        color: AppTheme.primaryColor,
                        backgroundColor: isDark
                            ? Colors.white10
                            : Colors.black12,
                      ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_isEditMode && _editBaseline == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sửa nội dung video')),
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_editLoadError == null) const CircularProgressIndicator(),
              Text(_editLoadError ?? 'Đang tải thông tin video…'),
              if (_editLoadError != null)
                TextButton(
                  onPressed: _loadVideoDetails,
                  child: const Text('Thử lại'),
                ),
            ],
          ),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : AppColors.lightTextPrimary;
    final hintColor = isDark ? Colors.white38 : Colors.black38;
    final subTextColor = isDark ? Colors.white54 : Colors.black54;
    final scaffoldBg = isDark
        ? AppTheme.backgroundColor
        : Theme.of(context).scaffoldBackgroundColor;
    final dividerColor = isDark ? Colors.white12 : Colors.black12;

    return Scaffold(
      backgroundColor: scaffoldBg,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back, color: textColor),
          onPressed: () {
            if (context.mounted && context.canPop()) {
              context.pop();
            }
          },
        ),
        title: Text(
          _isEditMode ? 'Sửa thông tin video' : 'Thêm thông tin video',
          style: TextStyle(
            color: textColor,
            fontWeight: FontWeight.bold,
            fontSize: 16,
          ),
        ),
        centerTitle: true,
      ),
      body: _isAiLoading
          ? const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryColor),
            )
          : Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Hộp xem trước và mô tả
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Container(
                                width: 110,
                                height: 160,
                                color: isDark
                                    ? Colors.white.withValues(alpha: 0.1)
                                    : Colors.black.withValues(alpha: 0.05),
                                child: _isEditMode
                                    ? (_previewUrl.isNotEmpty
                                          ? CachedNetworkImage(
                                              imageUrl: _previewUrl,
                                              fit: BoxFit.cover,
                                              memCacheWidth: 200,
                                              placeholder: (context, url) =>
                                                  Icon(
                                                    Icons.image,
                                                    color: isDark
                                                        ? Colors.white24
                                                        : Colors.black26,
                                                  ),
                                              errorWidget:
                                                  (context, url, error) => Icon(
                                                    Icons.image,
                                                    color: isDark
                                                        ? Colors.white24
                                                        : Colors.black26,
                                                  ),
                                            )
                                          : Icon(
                                              Icons.image,
                                              color: isDark
                                                  ? Colors.white24
                                                  : Colors.black26,
                                            ))
                                    : (_videoPlayerController != null &&
                                              _videoPlayerController!
                                                  .value
                                                  .isInitialized
                                          ? AspectRatio(
                                              aspectRatio:
                                                  _videoPlayerController!
                                                      .value
                                                      .aspectRatio,
                                              child: VideoPlayer(
                                                _videoPlayerController!,
                                              ),
                                            )
                                          : Center(
                                              child: Icon(
                                                Icons.play_arrow,
                                                color: isDark
                                                    ? Colors.white54
                                                    : Colors.black45,
                                                size: 30,
                                              ),
                                            )),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: TextField(
                                controller: _descController,
                                focusNode: _focusNode,
                                style: TextStyle(
                                  color: textColor,
                                  fontSize: 15,
                                ),
                                maxLines: 7,
                                decoration: InputDecoration(
                                  hintText:
                                      'Bạn muốn chia sẻ điều gì về video này?...',
                                  hintStyle: TextStyle(
                                    color: hintColor,
                                    fontSize: 14,
                                  ),
                                  border: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.zero,
                                  filled: false,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),

                        // Hàng phím hỗ trợ nhập liệu
                        Row(
                          children: [
                            _buildInputHelper(
                              icon: Icons.tag,
                              label: 'Hashtag',
                              onTap: _insertHashtagSymbol,
                            ),
                            const SizedBox(width: 12),
                            _buildInputHelper(
                              icon: Icons.auto_awesome,
                              label: 'Gợi ý AI',
                              onTap: _suggestHashtags,
                              isPrimary: true,
                            ),
                          ],
                        ),

                        const SizedBox(height: 24),
                        Divider(color: dividerColor),
                        const SizedBox(height: 12),

                        // === Phần 1: Chọn chủ đề video ("Video này nói về gì?") ===
                        _buildTopicSelectorSection(),

                        // Các trường thông tin ngữ cảnh theo chủ đề
                        _buildContextualFieldsSection(),

                        const SizedBox(height: 24),
                        Divider(color: dividerColor),
                        const SizedBox(height: 12),

                        // === Phần 2: Khai báo Quảng cáo / Tài trợ ===
                        Text(
                          'Khai báo nội dung thương mại',
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 12),

                        _buildSettingsGroup([
                          _buildSwitchTile(
                            title: 'Video có quảng cáo hoặc được tài trợ',
                            subtitle:
                                'Đánh dấu nếu bạn được trả tiền hoặc tặng quà để giới thiệu trong video.',
                            icon: Icons.campaign_outlined,
                            value: _isSponsored,
                            onChanged: (val) =>
                                setState(() => _isSponsored = val),
                          ),
                        ]),

                        const SizedBox(height: 24),
                        // === Phần 3: Quyền riêng tư & Chiến dịch ===
                        Text(
                          'Cài đặt quyền riêng tư',
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 12),

                        _buildSettingsGroup([
                          _buildSwitchTile(
                            title: 'Cho phép tải xuống',
                            subtitle: 'Người xem có thể lưu video này',
                            icon: Icons.download_rounded,
                            value: _allowDownload,
                            onChanged: (val) =>
                                setState(() => _allowDownload = val),
                          ),
                          Divider(color: dividerColor, height: 1),
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 4,
                            ),
                            leading: const Icon(
                              Icons.verified_user_rounded,
                              color: AppTheme.primaryColor,
                            ),
                            title: Text(
                              'Kiểm tra bản quyền tự động',
                              style: TextStyle(
                                color: textColor,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              'Video sẽ tự động được kiểm tra bản quyền AI khi đăng',
                              style: TextStyle(
                                color: subTextColor,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.primaryColor.withValues(
                                  alpha: 0.2,
                                ),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: const Text(
                                'TỰ ĐỘNG',
                                style: TextStyle(
                                  color: AppTheme.primaryColor,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                          ),
                        ]),

                        const SizedBox(height: 24),
                        Text(
                          'Chiến dịch quảng bá',
                          style: TextStyle(
                            color: textColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 12),

                        _buildSettingsGroup(
                          [
                            _buildSwitchTile(
                              title: '🌲 Đà Lạt Trong Tôi',
                              subtitle:
                                  'Tham gia chiến dịch để được ưu tiên hiển thị',
                              icon: Icons.eco_rounded,
                              iconColor: const Color(0xFF4CAF50),
                              value: _isDalatCampaign,
                              onChanged: (val) =>
                                  setState(() => _isDalatCampaign = val),
                              activeColor: const Color(0xFF4CAF50),
                            ),
                          ],
                          bgColor: const Color(
                            0xFF4CAF50,
                          ).withValues(alpha: 0.08),
                        ),

                        const SizedBox(height: 40),
                      ],
                    ),
                  ),
                ),

                // Nút hành động đăng/cập nhật cuối trang
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                  child: SafeArea(
                    top: false,
                    child: Container(
                      width: double.infinity,
                      height: 54,
                      decoration: BoxDecoration(
                        gradient: AppTheme.brandGradient,
                        borderRadius: BorderRadius.circular(12),
                        boxShadow: [
                          BoxShadow(
                            color: AppTheme.primaryColor.withValues(alpha: 0.3),
                            blurRadius: 12,
                            offset: const Offset(0, 4),
                          ),
                        ],
                      ),
                      child: ElevatedButton(
                        onPressed: _isEditMode ? _handleUpdate : _handlePublish,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          shadowColor: Colors.transparent,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: Text(
                          _isEditMode ? 'CẬP NHẬT VIDEO' : 'ĐĂNG VIDEO',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            letterSpacing: 0.5,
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

  Widget _buildTopicSelectorSection() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : AppColors.lightTextPrimary;

    final topics = [
      {
        'id': 'farming_experience',
        'icon': '🌾',
        'label': 'Kinh nghiệm làm nông',
      },
      {'id': 'garden_tour', 'icon': '🏡', 'label': 'Giới thiệu vườn'},
      {'id': 'product_intro', 'icon': '🛍️', 'label': 'Giới thiệu sản phẩm'},
      {'id': 'farmer_story', 'icon': '📖', 'label': 'Chuyện nhà nông'},
      {'id': 'other', 'icon': '📹', 'label': 'Nội dung khác'},
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Video này nói về gì?',
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
            if (_selectedTopic != null)
              TextButton(
                onPressed: () => setState(() => _selectedTopic = null),
                child: const Text(
                  'Bỏ chọn',
                  style: TextStyle(color: Colors.grey, fontSize: 12),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: topics.map((t) {
            final id = t['id'] as String;
            final isSelected = _selectedTopic == id;
            return ChoiceChip(
              label: Text('${t['icon']} ${t['label']}'),
              selected: isSelected,
              selectedColor: AppTheme.primaryColor,
              backgroundColor: isDark
                  ? Colors.white10
                  : Colors.black.withValues(alpha: 0.05),
              side: BorderSide(
                color: isSelected
                    ? AppTheme.primaryColor
                    : (isDark ? Colors.white12 : Colors.black12),
              ),
              labelStyle: TextStyle(
                color: isSelected ? Colors.white : textColor,
                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                fontSize: 13,
              ),
              onSelected: (selected) {
                setState(() {
                  _selectedTopic = selected ? id : null;
                });
              },
            );
          }).toList(),
        ),
      ],
    );
  }

  Widget _buildContextualFieldsSection() {
    if (_selectedTopic == null ||
        _selectedTopic == 'farmer_story' ||
        _selectedTopic == 'other') {
      return const SizedBox.shrink();
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textColor = isDark ? Colors.white : AppColors.lightTextPrimary;
    final subTextColor = isDark ? Colors.white60 : Colors.black54;
    final cardBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.black.withValues(alpha: 0.04);
    final borderColor = isDark
        ? Colors.white12
        : Colors.black.withValues(alpha: 0.08);

    if (_selectedTopic == 'farming_experience') {
      return Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Chi tiết kinh nghiệm (Không bắt buộc)',
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _cropController,
              style: TextStyle(color: textColor, fontSize: 14),
              decoration: InputDecoration(
                labelText: 'Cây trồng (ví dụ: Sầu riêng, Cà phê, Lúa...)',
                labelStyle: TextStyle(color: subTextColor, fontSize: 13),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _growthStageController,
              style: TextStyle(color: textColor, fontSize: 14),
              decoration: InputDecoration(
                labelText:
                    'Công việc / Giai đoạn (ví dụ: Làm đất, Bón phân...)',
                labelStyle: TextStyle(color: subTextColor, fontSize: 13),
                isDense: true,
              ),
            ),
          ],
        ),
      );
    }

    if (_selectedTopic == 'garden_tour') {
      return Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Thông tin nhà vườn (Không bắt buộc)',
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _regionController,
              style: TextStyle(color: textColor, fontSize: 14),
              decoration: InputDecoration(
                labelText:
                    'Khu vực / Địa điểm vườn (ví dụ: Đơn Dương, Lâm Đồng)',
                labelStyle: TextStyle(color: subTextColor, fontSize: 13),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _journalIdController,
              style: TextStyle(color: textColor, fontSize: 14),
              decoration: InputDecoration(
                labelText: 'Liên kết nhật ký mùa vụ (Mã nhật ký nếu có)',
                labelStyle: TextStyle(color: subTextColor, fontSize: 13),
                isDense: true,
              ),
            ),
          ],
        ),
      );
    }

    if (_selectedTopic == 'product_intro') {
      final currentUser = ref.watch(currentUserProvider);
      final userStoreAsync = currentUser != null
          ? ref.watch(userStoreStreamProvider(currentUser.uid))
          : const AsyncValue<StoreModel?>.data(null);
      final isSeller =
          userStoreAsync.valueOrNull != null &&
          userStoreAsync.valueOrNull?.status == 'approved';

      return Container(
        margin: const EdgeInsets.only(top: 16),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cardBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Gắn sản phẩm giới thiệu',
              style: TextStyle(
                color: textColor,
                fontWeight: FontWeight.bold,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 8),
            if (isSeller) ...[
              OutlinedButton.icon(
                onPressed: () => _pickProducts(userStoreAsync.valueOrNull!),
                icon: const Icon(Icons.add_shopping_cart),
                label: Text(
                  _productIdController.text.isEmpty
                      ? 'Chọn sản phẩm của gian hàng'
                      : 'Đã chọn ${_productIdController.text.split(',').length} sản phẩm — thay đổi',
                ),
              ),
            ] else ...[
              Text(
                'Bạn đang chia sẻ về sản phẩm nông nghiệp. Nếu muốn đăng bán trực tiếp trên ứng dụng, bạn có thể Đăng ký gian hàng.',
                style: TextStyle(
                  color: subTextColor,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppTheme.primaryColor,
                  side: const BorderSide(color: AppTheme.primaryColor),
                ),
                icon: const Icon(Icons.storefront, size: 16),
                label: const Text(
                  'Đăng ký gian hàng',
                  style: TextStyle(fontSize: 12),
                ),
                onPressed: () {
                  context.push('/store/register');
                },
              ),
            ],
          ],
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _buildInputHelper({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool isPrimary = false,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final primaryBg = isDark
        ? const Color(0xFF2B2B2D)
        : AppTheme.primaryColor.withValues(alpha: 0.1);
    final textColor = isDark ? Colors.white : AppColors.lightTextPrimary;
    final iconColor = isPrimary
        ? AppTheme.primaryColor
        : (isDark ? Colors.white70 : Colors.black54);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        decoration: BoxDecoration(
          color: isPrimary ? primaryBg : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: isPrimary
              ? null
              : Border.all(color: isDark ? Colors.white24 : Colors.black26),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: iconColor),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(
                color: isPrimary && !isDark ? AppTheme.primaryColor : textColor,
                fontSize: 13,
                fontWeight: isPrimary ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSettingsGroup(List<Widget> children, {Color? bgColor}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final defaultBg = isDark
        ? Colors.white.withValues(alpha: 0.05)
        : Colors.black.withValues(alpha: 0.04);
    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.08)
        : Colors.black.withValues(alpha: 0.08);

    return Material(
      color: bgColor ?? defaultBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: borderColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }

  Widget _buildSwitchTile({
    required String title,
    required String subtitle,
    required IconData icon,
    required bool value,
    required ValueChanged<bool> onChanged,
    Color? iconColor,
    Color? activeColor,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final titleColor = isDark ? Colors.white : AppColors.lightTextPrimary;
    final subTitleColor = isDark ? Colors.white54 : Colors.black54;

    return SwitchListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      activeColor: activeColor ?? AppTheme.primaryColor,
      title: Text(
        title,
        style: TextStyle(
          color: titleColor,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: subTitleColor, fontSize: 12),
      ),
      secondary: Icon(
        icon,
        color: iconColor ?? (isDark ? Colors.white70 : Colors.black54),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}
