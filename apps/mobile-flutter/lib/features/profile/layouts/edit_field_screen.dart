import '../../../core/router/detail_navigation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/validators.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/profile_provider.dart';
import '../models/profile_bio_preimage.dart';

/// Màn hình sửa đổi một trường thông tin riêng biệt (Username, Ngày sinh)
/// Port từ EditActivity.java
class EditFieldScreen extends ConsumerStatefulWidget {
  final String field;

  const EditFieldScreen({super.key, required this.field});

  @override
  ConsumerState<EditFieldScreen> createState() => _EditFieldScreenState();
}

class _EditFieldScreenState extends ConsumerState<EditFieldScreen> {
  final TextEditingController _controller = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _isSaving = false;
  bool _isModified = false;
  bool _isProfileLoading = true;
  bool _profileLoadFailed = false;
  String _errorText = '';
  String? _loadedUid;
  String _initialValue = '';
  int _loadGeneration = 0;
  ProfileBioPreimage? _bioPreimage;
  bool get _supportedField =>
      const {'username', 'birthdate', 'bio'}.contains(widget.field);

  void _resetAndLoad() {
    _loadGeneration++;
    _loadedUid = null;
    _bioPreimage = null;
    _isModified = false;
    _isSaving = false;
    _isProfileLoading = true;
    _initialValue = '';
    _controller.clear();
    _loadProfile();
  }

  @override
  void didUpdateWidget(covariant EditFieldScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.field != widget.field) _resetAndLoad();
  }

  void _closeEditor() {
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/profile/edit');
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (!mounted || _isProfileLoading) return;
      setState(() {
        _isModified = _controller.text.trim() != _initialValue;
      });
    });
    _loadProfile();
  }

  Future<void> _loadProfile({bool retry = false}) async {
    final uid = ref.read(currentUserProvider)?.uid;
    final generation = ++_loadGeneration;
    setState(() {
      _isProfileLoading = true;
      _profileLoadFailed = false;
      _loadedUid = null;
      _errorText = '';
    });
    try {
      if (uid == null || !_supportedField)
        throw StateError('Không thể mở trường hồ sơ này.');
      if (retry) ref.invalidate(currentUserProfileProvider);
      String value;
      ProfileBioPreimage? bioPreimage;
      if (widget.field == 'birthdate') {
        if (retry) ref.invalidate(userStatusProvider(uid));
        final account = await ref.read(userStatusProvider(uid).future);
        if (account == null || account.userId != uid)
          throw StateError('Không tải được tài khoản.');
        value = account.birthdate;
      } else if (widget.field == 'bio') {
        bioPreimage = await ref
            .read(profileRepositoryProvider)
            .readBioPreimage(uid);
        value = bioPreimage.value ?? '';
      } else {
        final profile = await ref.read(currentUserProfileProvider.future);
        if (profile == null || profile.userId != uid)
          throw StateError('Không tải được hồ sơ.');
        value = widget.field == 'username' ? profile.username : profile.bio;
      }
      if (!mounted ||
          generation != _loadGeneration ||
          ref.read(currentUserProvider)?.uid != uid)
        return;
      // Hydrate once without marking the form dirty or replacing a draft.
      if (!_isModified) {
        _bioPreimage = bioPreimage;
        _initialValue = value.trim();
        _controller.text = value;
      }
      setState(() {
        _loadedUid = uid;
        _isProfileLoading = false;
      });
    } catch (_) {
      if (!mounted ||
          generation != _loadGeneration ||
          ref.read(currentUserProvider)?.uid != uid)
        return;
      setState(() {
        _isProfileLoading = false;
        _profileLoadFailed = true;
        _errorText = 'Không tải được hồ sơ. Vui lòng thử lại.';
      });
    }
  }

  @override
  void dispose() {
    _loadGeneration++;
    _controller.dispose();
    super.dispose();
  }

  Future<void> _selectDate(BuildContext context) async {
    final uid = _loadedUid;
    final generation = _loadGeneration;
    if (uid == null || _isSaving || ref.read(currentUserProvider)?.uid != uid)
      return;
    final theme = Theme.of(context);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: DateTime(2000),
      firstDate: DateTime(1900),
      lastDate: DateTime.now(),
      builder: (context, child) {
        return Theme(
          data: theme.copyWith(
            colorScheme: theme.colorScheme.copyWith(
              primary: AppTheme.primaryColor,
              onPrimary: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null &&
        mounted &&
        generation == _loadGeneration &&
        ref.read(currentUserProvider)?.uid == uid) {
      final day = picked.day.toString().padLeft(2, '0');
      final month = picked.month.toString().padLeft(2, '0');
      final year = picked.year;
      setState(() {
        _controller.text = "$day/$month/$year";
        _errorText = '';
      });
    }
  }

  Future<void> _saveField(String uid) async {
    if (_isSaving ||
        _isProfileLoading ||
        _profileLoadFailed ||
        !_isModified ||
        !_supportedField ||
        _loadedUid != uid ||
        ref.read(currentUserProvider)?.uid != uid)
      return;
    if (widget.field == 'username' && _controller.text.trim().isEmpty) return;
    final generation = _loadGeneration;

    setState(() {
      _isSaving = true;
      _errorText = '';
    });

    final repo = ref.read(profileRepositoryProvider);
    final value = _controller.text.trim();

    try {
      if (widget.field == 'username') {
        // 1. Kiểm tra định dạng
        final error = Validators.validateUsername(value);
        if (error != null) {
          setState(() {
            _errorText = error;
            _isSaving = false;
          });
          return;
        }

        // 2. Lưu (Repo tự kiểm tra trùng lặp trên Firestore)
        final success = await repo.updateUsername(uid: uid, newUsername: value);
        if (!mounted ||
            generation != _loadGeneration ||
            ref.read(currentUserProvider)?.uid != uid)
          return;
        if (!success) {
          setState(() {
            _errorText = 'Username đã được sử dụng bởi tài khoản khác.';
            _isSaving = false;
          });
          return;
        }
      } else if (widget.field == 'birthdate') {
        // 1. Kiểm tra định dạng ngày sinh dd/mm/yyyy
        final error = Validators.validateBirthdate(value);
        if (error != null) {
          setState(() {
            _errorText = error;
            _isSaving = false;
          });
          return;
        }

        // 2. Lưu
        await repo.updateBirthdate(uid: uid, birthdate: value);
      } else if (widget.field == 'bio') {
        // Lưu tiểu sử
        final expected = _bioPreimage;
        if (expected == null) throw StateError('Chưa tải được tiểu sử gốc.');
        await repo.updateBio(uid, value, expected: expected);
      }

      // 3. Làm mới auth profile
      if (!mounted ||
          generation != _loadGeneration ||
          ref.read(currentUserProvider)?.uid != uid)
        return;
      ref.invalidate(currentUserProfileProvider);
      if (widget.field == 'birthdate') ref.invalidate(userStatusProvider(uid));

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã cập nhật thông tin thành công!')),
        );
        _closeEditor();
      }
    } catch (e) {
      if (!mounted ||
          generation != _loadGeneration ||
          ref.read(currentUserProvider)?.uid != uid)
        return;
      setState(() {
        _errorText = 'Lỗi cập nhật: ${e.toString()}';
        _isSaving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentUser = ref.watch(currentUserProvider);
    ref.listen(currentUserProvider.select((user) => user?.uid), (
      previous,
      next,
    ) {
      if (previous == next) return;
      _resetAndLoad();
    });
    final isUsername = widget.field == 'username';
    final isBirthdate = widget.field == 'birthdate';
    final isBio = widget.field == 'bio';
    final title = isUsername
        ? 'Thay đổi Username'
        : isBirthdate
        ? 'Thay đổi ngày sinh'
        : 'Thay đổi tiểu sử';
    final label = isUsername
        ? 'Username'
        : isBirthdate
        ? 'Ngày sinh (DD/MM/YYYY)'
        : 'Tiểu sử';

    final canEdit =
        _supportedField &&
        currentUser != null &&
        _loadedUid == currentUser.uid &&
        !_isProfileLoading &&
        !_profileLoadFailed &&
        !_isSaving;
    final canSave =
        canEdit &&
        _isModified &&
        (!isUsername || _controller.text.trim().isNotEmpty);

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: DetailAppBar(
        backgroundColor: theme.scaffoldBackgroundColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.close, color: theme.colorScheme.onSurface),
          onPressed: _closeEditor,
        ),
        title: Text(
          title,
          style: TextStyle(
            color: theme.colorScheme.onSurface,
            fontWeight: FontWeight.bold,
            fontSize: 17,
          ),
        ),
        actions: [
          TextButton(
            onPressed: canSave ? () => _saveField(currentUser.uid) : null,
            child: Text(
              'Lưu',
              style: TextStyle(
                color: canSave
                    ? theme.colorScheme.primary
                    : theme.colorScheme.onSurface.withValues(alpha: 0.3),
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_isProfileLoading) const LinearProgressIndicator(),
              Text(
                label,
                style: TextStyle(
                  color: theme.colorScheme.onSurfaceVariant.withValues(
                    alpha: 0.8,
                  ),
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),

              // Ô nhập dữ liệu
              TextFormField(
                controller: _controller,
                enabled: canEdit,
                style: TextStyle(
                  color: theme.colorScheme.onSurface,
                  fontSize: 16,
                ),
                keyboardType: isUsername || isBio
                    ? TextInputType.text
                    : TextInputType.datetime,
                maxLength: isBio ? 80 : null,
                decoration: InputDecoration(
                  hintText: isUsername
                      ? 'Nhập username mới...'
                      : isBio
                      ? 'Nhập tiểu sử mới...'
                      : '01/01/2000',
                  hintStyle: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.5,
                    ),
                  ),
                  suffixIcon: isBirthdate
                      ? IconButton(
                          icon: Icon(
                            Icons.calendar_today,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          onPressed: canEdit
                              ? () => _selectDate(context)
                              : null,
                        )
                      : null,
                  focusedBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: theme.colorScheme.primary,
                      width: 2,
                    ),
                  ),
                  enabledBorder: UnderlineInputBorder(
                    borderSide: BorderSide(
                      color: theme.colorScheme.outlineVariant,
                    ),
                  ),
                  counterStyle: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.7,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),

              // Báo lỗi nếu có
              if (_errorText.isNotEmpty)
                Text(
                  _errorText,
                  style: TextStyle(
                    color: theme.colorScheme.error,
                    fontSize: 13,
                  ),
                ),
              if (_profileLoadFailed)
                TextButton(
                  onPressed: () => _loadProfile(retry: true),
                  child: const Text('Thử lại'),
                ),

              const SizedBox(height: 24),

              // Mô tả điều khoản của Username giống TikTok
              if (isUsername)
                Text(
                  'Username cần 3–30 chữ thường, chữ số hoặc dấu gạch dưới. Việc thay đổi username sẽ làm thay đổi đường dẫn trang cá nhân của bạn.',
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant.withValues(
                      alpha: 0.7,
                    ),
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
