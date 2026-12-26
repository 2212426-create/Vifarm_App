import '../../../core/router/detail_navigation.dart';
import 'package:geolocator/geolocator.dart';
import '../../near_me/services/geocoding_service.dart';
import '../../near_me/services/nearby_distance.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:file_selector/file_selector.dart' as file_selector;

import '../../../core/theme/app_colors.dart';
import '../../auth/providers/auth_provider.dart';
import '../models/store_model.dart';
import '../repositories/store_repository.dart';
import '../widgets/private_store_documents.dart';
import '../widgets/verification_document_preview.dart';

enum DocumentUploadStatus { localPicked, uploading, success, failed }

class VerificationDocumentItem {
  final String id;
  final XFile? localFile;
  String? fileName;
  String? documentId;
  DocumentUploadStatus status;
  String? errorMessage;

  VerificationDocumentItem({
    required this.id,
    this.localFile,
    this.fileName,
    this.documentId,
    this.status = DocumentUploadStatus.localPicked,
    this.errorMessage,
  });
}

/// Màn hình Đăng ký Gian hàng Bán hàng Đa bước (Có Lưu nháp & Tải giấy tờ)
class StoreRegistrationScreen extends ConsumerStatefulWidget {
  const StoreRegistrationScreen({super.key});

  @override
  ConsumerState<StoreRegistrationScreen> createState() =>
      _StoreRegistrationScreenState();
}

class _StoreRegistrationScreenState
    extends ConsumerState<StoreRegistrationScreen> {
  bool _isLocatingGps = false;
  double? _latitude;
  double? _longitude;

  Future<void> _fetchGpsAndAddress() async {
    if (!_ownsForm || _isSubmitting || _isLocatingGps) return;
    setState(() => _isLocatingGps = true);
    try {
      final pos = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 15),
        ),
      );
      if (!_ownsForm) return;
      if (!validCoordinates(pos.latitude, pos.longitude) ||
          !pos.accuracy.isFinite ||
          pos.accuracy <= 0 ||
          pos.accuracy > 1000 ||
          DateTime.now().difference(pos.timestamp) >
              const Duration(minutes: 2)) {
        throw StateError(
          'Vị trí cũ hoặc sai số quá lớn. Vui lòng lấy lại GPS.',
        );
      }
      _latitude = pos.latitude;
      _longitude = pos.longitude;

      final geocoded = await reverseGeocode(pos.latitude, pos.longitude);
      if (!_ownsForm) return;
      if (geocoded != null) {
        if (geocoded.fullAddress.isNotEmpty) {
          _addressController.text = geocoded.fullAddress;
        }
        if (geocoded.region.isNotEmpty) {
          _regionController.text = geocoded.region;
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Đã lấy GPS: ${_addressController.text} (±${pos.accuracy.round()}m)',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Không thể lấy vị trí GPS: $e')));
      }
    } finally {
      if (mounted) setState(() => _isLocatingGps = false);
    }
  }

  int _currentStep = 0;
  bool _allowPop = false;
  final _step1FormKey = GlobalKey<FormState>();
  final _step2FormKey = GlobalKey<FormState>();
  final _step3FormKey = GlobalKey<FormState>();

  // Step 1: Type
  String _storeType = 'individual'; // 'individual' | 'business'
  String _businessSubtype = 'enterprise'; // 'enterprise' | 'agent' | 'coop'

  // Step 2: Details
  final _storeNameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _contactNameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _regionController = TextEditingController(text: 'Lâm Đồng');
  final _addressController = TextEditingController();
  final _pickupLocationController = TextEditingController();

  String _avatarUrl = '';
  String _coverUrl = '';

  final List<String> _selectedCategories = ['Nông sản'];
  final List<String> _selectedFulfillment = ['pickup', 'agreed_delivery'];

  // Step 3: Verification
  final _taxCodeController = TextEditingController();
  final _representativeController = TextEditingController();
  final List<VerificationDocumentItem> _verificationDocItems = [];

  bool _isUploadingMedia = false;
  bool _isSubmitting = false;
  String? _existingStoreId;
  StoreModel? _draftBaseline;
  Map<String, dynamic> _privateDraftBaseline = {
    'documentIds': <String>[],
    'taxCode': '',
    'representative': '',
  };
  int _loadedVersion = 1;
  String? _loadError;
  bool _loadingRegistration = true;
  String? _formUid;

  bool get _ownsForm =>
      mounted &&
      _formUid != null &&
      ref.read(currentUserProvider)?.uid == _formUid;

  bool get _documentsUploading => _verificationDocItems.any(
    (item) => item.status == DocumentUploadStatus.uploading,
  );

  final ImagePicker _picker = ImagePicker();

  final List<String> _allCategories = [
    'Nông sản',
    'Vật tư nông nghiệp',
    'Phân bón & Thuốc BVTV',
    'Cây giống & Hạt giống',
    'Thiết bị & Máy nông nghiệp',
  ];

  final Map<String, String> _fulfillmentLabels = {
    'pickup': 'Bán tại vườn / kho',
    'agreed_delivery': 'Tự vận chuyển / Gửi xe',
    'truck_delivery': 'Xe tải tận nơi',
  };

  @override
  void initState() {
    super.initState();
    _loadExistingDraft();
  }

  Future<void> _loadExistingDraft() async {
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null) {
      if (mounted) setState(() => _loadingRegistration = false);
      return;
    }
    _formUid = currentUser.uid;

    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    if (profile != null) {
      if (profile.fullname.isNotEmpty) {
        _contactNameController.text = profile.fullname;
      }
    }
    if (currentUser.phoneNumber != null &&
        currentUser.phoneNumber!.isNotEmpty) {
      _phoneController.text = currentUser.phoneNumber!;
    }

    try {
      final store = await ref
          .read(storeRepositoryProvider)
          .getStoreByOwner(currentUser.uid)
          .timeout(const Duration(seconds: 15));
      if (store != null &&
          mounted &&
          ref.read(currentUserProvider)?.uid == currentUser.uid) {
        final private = await ref
            .read(storeRepositoryProvider)
            .privateRegistration(store.storeId);
        if (!mounted || ref.read(currentUserProvider)?.uid != currentUser.uid)
          return;
        _loadedVersion = store.version;
        _draftBaseline = store;
        _privateDraftBaseline = {
          'documentIds': List<String>.from(
            private['documentIds'] as List? ?? [],
          ),
          'taxCode': private['taxCode'] as String? ?? '',
          'representative': private['representative'] as String? ?? '',
        };
        _latitude = store.latitude;
        _longitude = store.longitude;
        _existingStoreId = store.storeId;
        _storeType = store.storeType;
        if (store.businessSubtype != null)
          _businessSubtype = store.businessSubtype!;
        _storeNameController.text = store.storeName;
        _descriptionController.text = store.description;
        if (store.contactName.isNotEmpty)
          _contactNameController.text = store.contactName;
        if (store.phone.isNotEmpty) _phoneController.text = store.phone;
        if (store.region.isNotEmpty) _regionController.text = store.region;
        if (store.address.isNotEmpty) _addressController.text = store.address;
        if (store.pickupLocation != null)
          _pickupLocationController.text = store.pickupLocation!;
        _avatarUrl = store.avatarUrl;
        _coverUrl = store.coverUrl;
        if (store.targetCategories.isNotEmpty) {
          _selectedCategories.clear();
          _selectedCategories.addAll(store.targetCategories);
        }
        if (store.fulfillmentMethods.isNotEmpty) {
          _selectedFulfillment.clear();
          _selectedFulfillment.addAll(store.fulfillmentMethods);
        }
        _taxCodeController.text = private['taxCode'] as String? ?? '';
        _representativeController.text =
            private['representative'] as String? ?? '';
        _verificationDocItems.clear();
        for (final documentId in List<String>.from(
          private['documentIds'] as List? ?? [],
        )) {
          _verificationDocItems.add(
            VerificationDocumentItem(
              id: documentId,
              documentId: documentId,
              fileName: 'Giấy tờ xác minh đã lưu',
              status: DocumentUploadStatus.success,
            ),
          );
        }
        setState(() => _loadError = null);
      }
    } catch (_) {
      if (mounted)
        setState(
          () => _loadError =
              'Không tải được hồ sơ. Hãy thử lại trước khi chỉnh sửa.',
        );
    } finally {
      if (mounted) setState(() => _loadingRegistration = false);
    }
  }

  @override
  void dispose() {
    _storeNameController.dispose();
    _descriptionController.dispose();
    _contactNameController.dispose();
    _phoneController.dispose();
    _regionController.dispose();
    _addressController.dispose();
    _pickupLocationController.dispose();
    _taxCodeController.dispose();
    _representativeController.dispose();
    super.dispose();
  }

  Future<void> _pickAndUploadImage(String type) async {
    if (!_ownsForm || _isSubmitting || _isUploadingMedia) return;
    final XFile? file = await _picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 85,
    );
    if (file == null || !_ownsForm || _isSubmitting) return;

    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null) return;

    setState(() => _isUploadingMedia = true);

    try {
      final downloadUrl = await ref
          .read(storeRepositoryProvider)
          .uploadStoreMedia(ownerId: currentUser.uid, file: file, type: type);

      if (mounted &&
          _ownsForm &&
          ref.read(currentUserProvider)?.uid == currentUser.uid) {
        setState(() {
          if (type == 'avatar') _avatarUrl = downloadUrl;
          if (type == 'cover') _coverUrl = downloadUrl;
        });

        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tải ảnh gian hàng thành công!')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không tải được ảnh gian hàng. Vui lòng thử lại.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isUploadingMedia = false);
    }
  }

  Future<void> _pickAndUploadDoc() async {
    if (!_ownsForm || _isSubmitting || _documentsUploading) return;
    const accepted = <file_selector.XTypeGroup>[
      file_selector.XTypeGroup(
        label: 'Giấy tờ xác minh',
        extensions: <String>['png', 'jpg', 'jpeg', 'pdf'],
        mimeTypes: <String>['image/png', 'image/jpeg', 'application/pdf'],
      ),
    ];
    final file = await file_selector.openFile(acceptedTypeGroups: accepted);
    if (!_ownsForm || _isSubmitting) return;
    if (file == null)
      return; // Silent return without altering previous selection

    final docItem = VerificationDocumentItem(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      localFile: file,
      fileName: file.name,
      status: DocumentUploadStatus.uploading,
    );

    setState(() {
      _verificationDocItems.add(docItem);
    });

    await _uploadDocItem(docItem);
  }

  Future<void> _uploadDocItem(VerificationDocumentItem docItem) async {
    if (!_ownsForm || _isSubmitting) return;
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null || docItem.localFile == null) return;

    setState(() {
      docItem.status = DocumentUploadStatus.uploading;
      docItem.errorMessage = null;
    });

    try {
      await _ensureDraftIdentity();
      if (!_ownsForm) return;
      final downloadUrl = await ref
          .read(storeRepositoryProvider)
          .uploadStoreMedia(
            ownerId: currentUser.uid,
            file: docItem.localFile!,
            type: 'doc',
            storeId: _existingStoreId,
            requestId: docItem.id,
          );

      if (mounted &&
          _ownsForm &&
          ref.read(currentUserProvider)?.uid == currentUser.uid) {
        setState(() {
          docItem.documentId = downloadUrl;
          docItem.status = DocumentUploadStatus.success;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Tải giấy tờ xác minh thành công!')),
        );
      }
    } catch (e) {
      debugPrint(
        '[StoreRegistration] Verification upload failed (${e.runtimeType}).',
      );
      if (mounted) {
        setState(() {
          docItem.status = DocumentUploadStatus.failed;
          docItem.errorMessage = e is StateError
              ? e.message.toString()
              : 'Không tải được giấy tờ xác minh. Bấm Thử lại.';
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Không tải được giấy tờ xác minh. Vui lòng thử lại.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  List<String> get _selectedDocumentIds {
    return _verificationDocItems
        .where(
          (d) =>
              d.status == DocumentUploadStatus.success &&
              d.documentId != null &&
              d.documentId!.isNotEmpty,
        )
        .map((d) => d.documentId!)
        .toList();
  }

  StoreModel _buildStoreFromForm(String status) {
    final currentUser = ref.read(currentUserProvider)!;
    final profile = ref.read(currentUserProfileProvider).valueOrNull;

    return StoreModel(
      storeId: _existingStoreId ?? '',
      ownerId: currentUser.uid,
      ownerName: profile?.username ?? currentUser.email?.split('@')[0] ?? '',
      storeType: _storeType,
      businessSubtype: _storeType == 'business' ? _businessSubtype : null,
      storeName: _storeNameController.text.trim(),
      avatarUrl: _avatarUrl,
      coverUrl: _coverUrl,
      description: _descriptionController.text.trim(),
      contactName: _contactNameController.text.trim(),
      phone: _phoneController.text.trim(),
      address: _addressController.text.trim(),
      region: _regionController.text.trim(),
      pickupLocation: _pickupLocationController.text.trim().isNotEmpty
          ? _pickupLocationController.text.trim()
          : null,
      latitude: _latitude,
      longitude: _longitude,
      targetCategories: List.of(_selectedCategories),
      fulfillmentMethods: List.of(_selectedFulfillment),
      verificationDocs: _selectedDocumentIds,
      taxCode: _taxCodeController.text.trim().isNotEmpty
          ? _taxCodeController.text.trim()
          : null,
      representative: _representativeController.text.trim().isNotEmpty
          ? _representativeController.text.trim()
          : null,
      status: status,
      version: _loadedVersion,
      operatingStatus: 'active',
      createdAt: DateTime.now().millisecondsSinceEpoch,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  Future<void> _ensureDraftIdentity() async {
    if (_existingStoreId != null) return;
    final repository = ref.read(storeRepositoryProvider);
    await repository.ensureAtomicDraftSupport();
    if (!_ownsForm) throw StateError('Phiên đăng nhập đã thay đổi.');
    final initial = _buildStoreFromForm('draft');
    final id = await repository.saveStoreDraft(initial);
    if (!_ownsForm) throw StateError('Phiên đăng nhập đã thay đổi.');
    _existingStoreId = id;
    _draftBaseline = initial;
  }

  Future<String> _persistDraft() async {
    final repository = ref.read(storeRepositoryProvider);
    await repository.ensureAtomicDraftSupport();
    if (!_ownsForm) throw StateError('Phiên đăng nhập đã thay đổi.');
    await _ensureDraftIdentity();
    final draft = _buildStoreFromForm('draft');
    final baseline = _draftBaseline;
    if (baseline == null) throw StateError('Cần tải hồ sơ trước khi lưu.');
    await repository.saveRegistrationDraft(
      draft,
      expected: baseline,
      expectedPrivate: _privateDraftBaseline,
    );
    if (!_ownsForm) throw StateError('Phiên đăng nhập đã thay đổi.');
    _draftBaseline = draft;
    _privateDraftBaseline = {
      'documentIds': List<String>.from(draft.verificationDocs),
      'taxCode': draft.taxCode ?? '',
      'representative': draft.representative ?? '',
    };
    return _existingStoreId!;
  }

  Future<bool> _saveDraft() async {
    if (!_ownsForm ||
        _isSubmitting ||
        _isUploadingMedia ||
        _isLocatingGps ||
        _documentsUploading)
      return false;
    if (_verificationDocItems.any(
      (d) => d.status != DocumentUploadStatus.success,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Giấy tờ chưa tải thành công. Hãy thử lại hoặc gỡ tệp trước khi lưu nháp.',
          ),
        ),
      );
      return false;
    }
    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null) return false;

    setState(() => _isSubmitting = true);
    try {
      await _persistDraft();
      if (!_ownsForm || currentUser.uid != _formUid) return false;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Đã lưu bản nháp đăng ký gian hàng!')),
        );
      }
      return true;
    } catch (e) {
      if (_ownsForm) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Chưa lưu được bản nháp. ${e is StateError ? e.message : "Vui lòng thử lại."}',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _isSubmitting = false);
    }
  }

  Future<void> _submitRegistration() async {
    if (!_ownsForm || _isSubmitting || _isUploadingMedia || _isLocatingGps)
      return;
    if (_storeNameController.text.trim().isEmpty ||
        _contactNameController.text.trim().isEmpty ||
        _phoneController.text.trim().isEmpty ||
        _addressController.text.trim().isEmpty ||
        _regionController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Vui lòng điền đầy đủ thông tin bắt buộc trước khi gửi!',
          ),
        ),
      );
      setState(() => _currentStep = 1);
      return;
    }

    if (_selectedCategories.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Vui lòng chọn ít nhất 1 danh mục kinh doanh chủ lực!'),
        ),
      );
      setState(() => _currentStep = 1);
      return;
    }

    final hasPendingUploads = _verificationDocItems.any(
      (d) => d.status == DocumentUploadStatus.uploading,
    );
    if (hasPendingUploads) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Vui lòng chờ tệp tài liệu hoàn tất tải lên trước khi gửi!',
          ),
        ),
      );
      return;
    }

    if (_verificationDocItems.any(
      (d) => d.status != DocumentUploadStatus.success,
    )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Có giấy tờ chưa tải thành công. Hãy thử lại hoặc gỡ tệp trước khi gửi.',
          ),
        ),
      );
      return;
    }

    final currentUser = ref.read(currentUserProvider);
    if (currentUser == null) return;

    setState(() => _isSubmitting = true);
    var submitted = false;
    try {
      await _persistDraft();
      if (!_ownsForm) return;
      final store = _buildStoreFromForm('pending');
      await ref.read(storeRepositoryProvider).submitStoreRegistration(store);
      submitted = true;

      if (!_ownsForm || currentUser.uid != _formUid) return;

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Gửi hồ sơ đăng ký thành công! Đang chờ BQT xét duyệt.',
            ),
          ),
        );
        if (context.canPop()) {
          context.pop();
        } else {
          context.go('/my-farm');
        }
      }
    } catch (e) {
      if (_ownsForm) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Chưa gửi được hồ sơ. ${e is StateError ? e.message : "Vui lòng thử lại."}',
            ),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted && !submitted) setState(() => _isSubmitting = false);
    }
  }

  void _nextStep() {
    if (_currentStep == 0) {
      if (_step1FormKey.currentState?.validate() ?? true) {
        setState(() => _currentStep = 1);
      }
    } else if (_currentStep == 1) {
      if (_step2FormKey.currentState?.validate() ?? false) {
        if (_selectedCategories.isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Vui lòng chọn ít nhất 1 danh mục kinh doanh chủ lực!',
              ),
            ),
          );
          return;
        }
        setState(() => _currentStep = 2);
      }
    } else if (_currentStep == 2) {
      if (_storeType == 'business') {
        if (_step3FormKey.currentState?.validate() ?? false) {
          setState(() => _currentStep = 3);
        }
      } else {
        setState(() => _currentStep = 3);
      }
    } else if (_currentStep == 3) {
      _submitRegistration();
    }
  }

  void _prevStep() {
    if (_currentStep > 0) {
      setState(() => _currentStep -= 1);
    }
  }

  Future<bool> _handlePopScope() async {
    if (_isSubmitting ||
        _isUploadingMedia ||
        _isLocatingGps ||
        _documentsUploading)
      return false;
    if (_currentStep > 0) {
      setState(() => _currentStep -= 1);
      return false;
    }

    // At step 0, prompt confirmation dialog
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Thoát đăng ký bán hàng?'),
        content: const Text(
          'Bạn có muốn lưu bản nháp hồ sơ trước khi thoát không?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'discard'),
            child: const Text(
              'Bỏ thay đổi',
              style: TextStyle(color: Colors.red),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, 'cancel'),
            child: const Text('Tiếp tục chỉnh sửa'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, 'save'),
            child: const Text('Lưu nháp & Thoát'),
          ),
        ],
      ),
    );

    if (result == 'save') {
      return await _saveDraft();
    } else if (result == 'discard') {
      return true;
    }
    return false;
  }

  Widget _buildStepHeader() {
    final steps = [
      '1. Hình thức',
      '2. Gian hàng',
      '3. Xác minh',
      '4. Kiểm tra',
    ];

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      color: Theme.of(context).brightness == Brightness.dark
          ? AppColors.darkSurface
          : Colors.green.shade50,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: List.generate(steps.length, (index) {
          final isActive = index == _currentStep;
          final isCompleted = index < _currentStep;

          return InkWell(
            onTap: isCompleted
                ? () {
                    setState(() => _currentStep = index);
                  }
                : null,
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: isCompleted
                        ? Colors.green
                        : (isActive ? AppColors.primary : Colors.grey.shade400),
                  ),
                  child: isCompleted
                      ? const Icon(Icons.check, size: 12, color: Colors.white)
                      : Text(
                          '${index + 1}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                ),
                const SizedBox(width: 4),
                Text(
                  steps[index].split('. ')[1],
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                    color: isActive
                        ? AppColors.primary
                        : (isCompleted ? Colors.green : Colors.grey),
                  ),
                ),
              ],
            ),
          );
        }),
      ),
    );
  }

  Widget _buildStep1Content() {
    return Form(
      key: _step1FormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Chọn Hình thức Bán hàng',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Lựa chọn mô hình phù hợp nhất với hoạt động kinh doanh của bạn.',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 16),

          Card(
            child: Column(
              children: [
                RadioListTile<String>(
                  title: const Text(
                    'Cá nhân / Nhà vườn',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    'Bán nông sản, trái cây thu hoạch trực tiếp từ vườn nhà',
                  ),
                  value: 'individual',
                  groupValue: _storeType,
                  activeColor: AppColors.primary,
                  onChanged: (val) {
                    if (val != null) setState(() => _storeType = val);
                  },
                ),
                const Divider(height: 1),
                RadioListTile<String>(
                  title: const Text(
                    'Đơn vị kinh doanh',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: const Text(
                    'Doanh nghiệp, Đại lý vật tư, Hợp tác xã (HTX)',
                  ),
                  value: 'business',
                  groupValue: _storeType,
                  activeColor: AppColors.primary,
                  onChanged: (val) {
                    if (val != null) setState(() => _storeType = val);
                  },
                ),
              ],
            ),
          ),

          if (_storeType == 'business') ...[
            const SizedBox(height: 16),
            const Text(
              'Loại hình kinh doanh cụ thể:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              value: _businessSubtype,
              decoration: const InputDecoration(
                labelText: 'Loại hình kinh doanh *',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'enterprise',
                  child: Text('Doanh nghiệp nông nghiệp'),
                ),
                DropdownMenuItem(
                  value: 'agent',
                  child: Text('Đại lý vật tư / Phân bón / Hạt giống'),
                ),
                DropdownMenuItem(
                  value: 'coop',
                  child: Text('Hợp tác xã (HTX) Nông nghiệp'),
                ),
              ],
              onChanged: (val) {
                if (val != null) setState(() => _businessSubtype = val);
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStep2Content() {
    return Form(
      key: _step2FormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Thông tin Gian hàng & Liên hệ',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 16),

          TextFormField(
            controller: _storeNameController,
            decoration: const InputDecoration(
              labelText: 'Tên gian hàng *',
              hintText: 'VD: Nông sản Sạch Đức Trọng / Đại lý VTNN Phú Nông',
              border: OutlineInputBorder(),
            ),
            validator: (v) => v == null || v.trim().isEmpty
                ? 'Vui lòng nhập tên gian hàng'
                : null,
          ),
          const SizedBox(height: 12),

          TextFormField(
            controller: _contactNameController,
            decoration: const InputDecoration(
              labelText: 'Người đại diện / Liên hệ *',
              hintText: 'VD: Nguyễn Văn Nam',
              border: OutlineInputBorder(),
            ),
            validator: (v) => v == null || v.trim().isEmpty
                ? 'Vui lòng nhập tên người liên hệ'
                : null,
          ),
          const SizedBox(height: 12),

          TextFormField(
            controller: _phoneController,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Số điện thoại liên hệ *',
              hintText: 'VD: 0912345678',
              border: OutlineInputBorder(),
            ),
            validator: (v) => v == null || v.trim().isEmpty
                ? 'Vui lòng nhập số điện thoại'
                : null,
          ),
          const SizedBox(height: 12),

          OutlinedButton.icon(
            onPressed: _isLocatingGps ? null : _fetchGpsAndAddress,
            icon: _isLocatingGps
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.my_location),
            label: Text(
              _latitude != null
                  ? 'GPS: ${_latitude!.toStringAsFixed(4)}, ${_longitude!.toStringAsFixed(4)} (Bấm để lấy lại)'
                  : 'Lấy vị trí GPS & Điền địa chỉ',
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _regionController,
                  decoration: const InputDecoration(
                    labelText: 'Tỉnh / Khu vực *',
                    hintText: 'VD: Lâm Đồng',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Vui lòng nhập khu vực'
                      : null,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: _addressController,
                  decoration: const InputDecoration(
                    labelText: 'Địa chỉ chi tiết *',
                    hintText: 'VD: Thôn 3, Đức Trọng',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? 'Vui lòng nhập địa chỉ'
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          TextFormField(
            controller: _pickupLocationController,
            decoration: const InputDecoration(
              labelText: 'Địa điểm trung chuyển / Nhận hàng (Không bắt buộc)',
              hintText: 'VD: Bến xe Đức Trọng / Kho QL20',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),

          // Categories
          const Text(
            'Danh mục kinh doanh chủ lực *:',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _allCategories.map((cat) {
              final isSelected = _selectedCategories.contains(cat);
              return FilterChip(
                label: Text(cat, style: const TextStyle(fontSize: 12)),
                selected: isSelected,
                selectedColor: AppColors.primary,
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _selectedCategories.add(cat);
                    } else {
                      _selectedCategories.remove(cat);
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          // Fulfillment
          const Text(
            'Phương thức giao / nhận hàng *:',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: _fulfillmentLabels.entries.map((entry) {
              final isSelected = _selectedFulfillment.contains(entry.key);
              return FilterChip(
                label: Text(entry.value, style: const TextStyle(fontSize: 12)),
                selected: isSelected,
                selectedColor: AppColors.primary,
                onSelected: (selected) {
                  setState(() {
                    if (selected) {
                      _selectedFulfillment.add(entry.key);
                    } else {
                      if (_selectedFulfillment.length > 1) {
                        _selectedFulfillment.remove(entry.key);
                      }
                    }
                  });
                },
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          // Avatar & Cover Image Selectors
          const Text(
            'Hình ảnh Gian hàng:',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.account_box),
                  label: const Text(
                    'Avatar Gian hàng',
                    style: TextStyle(fontSize: 12),
                  ),
                  onPressed: _isUploadingMedia
                      ? null
                      : () => _pickAndUploadImage('avatar'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  icon: const Icon(Icons.image),
                  label: const Text(
                    'Ảnh bìa / Banner',
                    style: TextStyle(fontSize: 12),
                  ),
                  onPressed: _isUploadingMedia
                      ? null
                      : () => _pickAndUploadImage('cover'),
                ),
              ),
            ],
          ),
          if (_avatarUrl.isNotEmpty) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green, size: 16),
                const SizedBox(width: 6),
                const Text(
                  'Đã chọn Avatar gian hàng',
                  style: TextStyle(fontSize: 12, color: Colors.green),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _avatarUrl = ''),
                  child: const Text(
                    'Xóa',
                    style: TextStyle(color: Colors.red, fontSize: 11),
                  ),
                ),
              ],
            ),
          ],
          if (_coverUrl.isNotEmpty) ...[
            Row(
              children: [
                const Icon(Icons.check_circle, color: Colors.green, size: 16),
                const SizedBox(width: 6),
                const Text(
                  'Đã chọn Ảnh bìa gian hàng',
                  style: TextStyle(fontSize: 12, color: Colors.green),
                ),
                const Spacer(),
                TextButton(
                  onPressed: () => setState(() => _coverUrl = ''),
                  child: const Text(
                    'Xóa',
                    style: TextStyle(color: Colors.red, fontSize: 11),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 12),

          TextFormField(
            controller: _descriptionController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Giới thiệu gian hàng',
              hintText: 'Kinh nghiệm, sản phẩm chủ lực, cam kết chất lượng...',
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStep3Content() {
    return Form(
      key: _step3FormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Hồ sơ & Giấy tờ Xác minh',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Tải lên hình ảnh giấy tờ để BQT kiểm duyệt (CCCD / ĐKKD / Giấy chứng nhận HTX).',
            style: TextStyle(fontSize: 12, color: Colors.grey),
          ),
          const SizedBox(height: 16),

          if (_storeType == 'business') ...[
            TextFormField(
              controller: _taxCodeController,
              decoration: const InputDecoration(
                labelText: 'Mã số thuế / Mã ĐKKD *',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v == null || v.trim().isEmpty
                  ? 'Nhập mã số thuế / ĐKKD'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _representativeController,
              decoration: const InputDecoration(
                labelText: 'Người đại diện pháp luật *',
                border: OutlineInputBorder(),
              ),
              validator: (v) => v == null || v.trim().isEmpty
                  ? 'Nhập người đại diện pháp luật'
                  : null,
            ),
            const SizedBox(height: 16),
          ],

          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Giấy tờ xác minh (CCCD / ĐKKD / Giấy chứng nhận):',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 10),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.upload_file),
                    label: const Text('Tải tệp tài liệu xác minh'),
                    onPressed: _pickAndUploadDoc,
                  ),
                  const SizedBox(height: 12),
                  if (_verificationDocItems.isNotEmpty) ...[
                    Text(
                      'Đã chọn ${_verificationDocItems.length} tệp tài liệu:',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Column(
                      children: List.generate(_verificationDocItems.length, (
                        index,
                      ) {
                        final docItem = _verificationDocItems[index];

                        return Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            border: Border.all(color: Colors.grey.shade300),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Row(
                            children: [
                              // Local / Remote Image Thumbnail Preview
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: Container(
                                  width: 40,
                                  height: 40,
                                  color: Colors.grey.shade200,
                                  child: VerificationDocumentPreview(
                                    file: docItem.localFile,
                                    fileName: docItem.fileName,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),

                              // Document status & name
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      docItem.fileName ??
                                          'Tài liệu ${index + 1}',
                                      style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 2),
                                    _buildDocStatusWidget(docItem),
                                  ],
                                ),
                              ),

                              // Retry / Delete actions
                              if (docItem.status == DocumentUploadStatus.failed)
                                IconButton(
                                  icon: const Icon(
                                    Icons.refresh,
                                    color: Colors.orange,
                                    size: 20,
                                  ),
                                  tooltip: 'Thử lại tải lên',
                                  onPressed: () => _uploadDocItem(docItem),
                                ),

                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.red,
                                  size: 20,
                                ),
                                tooltip: 'Xóa tệp này',
                                onPressed: () {
                                  setState(() {
                                    _verificationDocItems.removeAt(index);
                                  });
                                },
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
                  ] else
                    const Text(
                      'Chưa có tệp tài liệu nào được chọn.',
                      style: TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDocStatusWidget(VerificationDocumentItem docItem) {
    switch (docItem.status) {
      case DocumentUploadStatus.uploading:
        return const Row(
          children: [
            SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: AppColors.primary,
              ),
            ),
            SizedBox(width: 6),
            Text(
              'Đang tải lên...',
              style: TextStyle(fontSize: 11, color: AppColors.primary),
            ),
          ],
        );
      case DocumentUploadStatus.success:
        return const Row(
          children: [
            Icon(Icons.check_circle, color: Colors.green, size: 14),
            SizedBox(width: 4),
            Text(
              'Tải lên thành công',
              style: TextStyle(
                fontSize: 11,
                color: Colors.green,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        );
      case DocumentUploadStatus.failed:
        return Row(
          children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 14),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                docItem.errorMessage ?? 'Tải lên thất bại',
                style: const TextStyle(
                  fontSize: 11,
                  color: Colors.red,
                  fontWeight: FontWeight.bold,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        );
      case DocumentUploadStatus.localPicked:
        return const Text(
          'Đã chọn trên máy',
          style: TextStyle(fontSize: 11, color: Colors.grey),
        );
    }
  }

  Widget _buildStep4Content() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Kiểm tra & Gửi Đăng ký',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: AppColors.primary,
          ),
        ),
        const SizedBox(height: 16),

        Card(
          elevation: 2,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Tóm tắt hồ sơ đăng ký gian hàng:',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                    fontSize: 15,
                  ),
                ),
                const Divider(),
                const SizedBox(height: 6),
                _buildSummaryRow('Tên gian hàng', _storeNameController.text),
                _buildSummaryRow(
                  'Hình thức',
                  _storeType == 'individual'
                      ? 'Cá nhân / Nhà vườn'
                      : 'Đơn vị kinh doanh',
                ),
                if (_storeType == 'business')
                  _buildSummaryRow(
                    'Loại hình',
                    _businessSubtype == 'enterprise'
                        ? 'Doanh nghiệp'
                        : (_businessSubtype == 'agent'
                              ? 'Đại lý vật tư'
                              : 'HTX'),
                  ),
                _buildSummaryRow('Người đại diện', _contactNameController.text),
                _buildSummaryRow('Số điện thoại', _phoneController.text),
                _buildSummaryRow('Khu vực', _regionController.text),
                _buildSummaryRow('Địa chỉ', _addressController.text),
                if (_pickupLocationController.text.isNotEmpty)
                  _buildSummaryRow(
                    'Địa điểm trung chuyển',
                    _pickupLocationController.text,
                  ),
                _buildSummaryRow(
                  'Danh mục chủ lực',
                  _selectedCategories.join(', '),
                ),
                _buildSummaryRow(
                  'Giao hàng',
                  _selectedFulfillment
                      .map((f) => _fulfillmentLabels[f] ?? f)
                      .join(', '),
                ),
                _buildSummaryRow(
                  'Tài liệu xác minh',
                  '${_selectedDocumentIds.length} tệp đã tải thành công',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),

        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.blue.shade50,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.blue.shade200),
          ),
          child: const Row(
            children: [
              Icon(Icons.shield, color: Colors.blue, size: 20),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  '🔒 Giấy tờ xác minh được lưu bảo mật và chỉ sử dụng cho Ban quản trị kiểm duyệt hồ sơ, không công khai lên ứng dụng.',
                  style: TextStyle(fontSize: 11, color: Colors.blue),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: const TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 12,
                color: Colors.grey,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value.isNotEmpty ? value : '—',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loadingRegistration)
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Đăng ký gian hàng')),
        body: const Center(child: CircularProgressIndicator()),
      );
    if (ref.watch(currentUserProvider)?.uid == null ||
        ref.watch(currentUserProvider)?.uid != _formUid)
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Đăng ký gian hàng')),
        body: const Center(
          child: Text('Phiên đăng nhập đã thay đổi. Hãy mở lại hồ sơ.'),
        ),
      );
    if (_loadError != null) {
      return Scaffold(
        appBar: DetailAppBar(title: const Text('Đăng ký gian hàng')),
        body: Center(
          child: TextButton(
            onPressed: () {
              setState(() {
                _loadError = null;
                _loadingRegistration = true;
              });
              _loadExistingDraft();
            },
            child: Text(_loadError!),
          ),
        ),
      );
    }

    return PopScope(
      canPop: _allowPop,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldPop = await _handlePopScope();
        if (shouldPop && context.mounted) {
          setState(() {
            _allowPop = true;
          });
          if (context.canPop()) {
            context.pop();
          } else {
            context.go('/my-farm');
          }
        }
      },
      child: Scaffold(
        appBar: DetailAppBar(
          title: const Text('Đăng Ký Bán Hàng'),
          actions: [
            if (_existingStoreId != null)
              IconButton(
                tooltip: 'Xem hồ sơ riêng tư đã lưu',
                icon: const Icon(Icons.folder_shared_outlined),
                onPressed: () {
                  final storeId = _existingStoreId!;
                  ref.invalidate(privateStoreRegistrationProvider(storeId));
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => SafeArea(
                      child: SingleChildScrollView(
                        child: Padding(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const CloseButton(),
                              PrivateStoreDocuments(storeId: storeId),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            TextButton.icon(
              icon: const Icon(
                Icons.bookmark_border,
                size: 18,
                color: AppColors.primary,
              ),
              label: const Text(
                'Lưu nháp',
                style: TextStyle(
                  color: AppColors.primary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              onPressed:
                  _isSubmitting || _isUploadingMedia || _documentsUploading
                  ? null
                  : _saveDraft,
            ),
          ],
        ),
        body: AbsorbPointer(
          absorbing: _isSubmitting,
          child: Column(
            children: [
              _buildStepHeader(),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: () {
                    switch (_currentStep) {
                      case 0:
                        return _buildStep1Content();
                      case 1:
                        return _buildStep2Content();
                      case 2:
                        return _buildStep3Content();
                      case 3:
                        return _buildStep4Content();
                      default:
                        return _buildStep1Content();
                    }
                  }(),
                ),
              ),

              // Pinned Bottom Action Bar
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? AppColors.darkSurface
                      : Colors.white,
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 4,
                      offset: Offset(0, -2),
                    ),
                  ],
                ),
                child: SafeArea(
                  child: Row(
                    children: [
                      if (_currentStep > 0) ...[
                        Expanded(
                          child: OutlinedButton(
                            onPressed: _isSubmitting ? null : _prevStep,
                            child: const Text('Quay lại'),
                          ),
                        ),
                        const SizedBox(width: 12),
                      ],
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primary,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                          onPressed: _isSubmitting
                              ? null
                              : (_currentStep == 3
                                    ? _submitRegistration
                                    : _nextStep),
                          child: _isSubmitting
                              ? const SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  _currentStep == 3
                                      ? 'Gửi đăng ký'
                                      : 'Tiếp tục',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
