from pathlib import Path
p=Path('apps/mobile-flutter/lib/features/video_feed/services/recsys_service.dart');s=p.read_text(encoding='utf-8')
s="import 'dart:async';\n"+s
s=s.replace('  String? _cachedApiUrl;', '''  final Duration healthTimeout, rtdbTimeout, resolutionDeadline, recommendTimeout;
  final String? configuredApiUrl;
  final Future<String?> Function()? prefsUrlReader;
  String? _cachedApiUrl;''')
s=s.replace('    http.Client? client,','''    this.healthTimeout = const Duration(milliseconds: 500),
    this.rtdbTimeout = const Duration(milliseconds: 500),
    this.resolutionDeadline = const Duration(seconds: 2),
    this.recommendTimeout = const Duration(seconds: 2),
    this.configuredApiUrl, this.prefsUrlReader,
    http.Client? client,''',1)
s=s.replace('.timeout(Duration(seconds: timeoutSeconds))','.timeout(healthTimeout)')
start=s.index('  Future<String?> _resolveApiUrl() async {');end=s.index('\n  ///',start)
s=s[:start]+'''  Future<String?> _resolveApiUrl() async {
    final deadline = DateTime.now().add(resolutionDeadline);
    final tried = <String>{};
    Future<String?> probe(String? raw, String source) async {
      if (raw == null || DateTime.now().isAfter(deadline)) return null;
      final clean = _cleanUrl(raw.trim());
      if (clean.isEmpty || !tried.add(clean)) return null;
      if (await _isHealthOk(clean)) { _lastUrlSource = source; return clean; }
      return null;
    }
    Future<String?> resolve() async {
      var found = await probe(configuredApiUrl ?? AppConstants.recSysApiUrl, 'Configured URL');
      if (found != null) return found;
      if (_database != null) {
        try {
          final snap = await _database.ref('server_config/recsys_url').get().timeout(rtdbTimeout);
          found = await probe(snap.value?.toString(), 'Firebase RTDB SDK');
          if (found != null) return found;
        } catch (_) {}
      }
      try {
        final response = await _client.get(Uri.parse('${AppConstants.rtdbUrl}server_config/recsys_url.json')).timeout(rtdbTimeout);
        if (response.statusCode == 200) {
          found = await probe(jsonDecode(response.body)?.toString(), 'Firebase RTDB REST');
          if (found != null) return found;
        }
      } catch (_) {}
      try {
        final saved = prefsUrlReader != null ? await prefsUrlReader!().timeout(rtdbTimeout) : (await SharedPreferences.getInstance().timeout(rtdbTimeout)).getString(AppConstants.recSysStorageKey);
        found = await probe(saved, 'SharedPreferences');
        if (found != null) return found;
      } catch (_) {}
      return null;
    }
    _cachedApiUrl = await resolve().timeout(resolutionDeadline, onTimeout: () => null);
    _lastCacheTime = DateTime.now();
    if (_cachedApiUrl == null) _lastUrlSource = 'Offline';
    return _cachedApiUrl;
  }
'''+s[end:]
s=s.replace(').timeout(const Duration(seconds: 4));', ').timeout(recommendTimeout);')
p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/lib/core/services/cloudinary_media_service.dart');s=p.read_text(encoding='utf-8').replace("import '../media/platform_media.dart';", "import 'package:http_parser/http_parser.dart';")
# Add byte callback throughout the shared implementation.
s=s.replace('    void Function(double progress)? onProgress,','    void Function(double progress)? onProgress,\n    void Function(int bytesSent, int totalBytes)? onBytesProgress,')
s=s.replace('      onProgress: onProgress,','      onProgress: onProgress,\n      onBytesProgress: onBytesProgress,')
start=s.index('    final request = MultipartRequestWithProgress(');end=s.index('\n    //',start)
s=s[:start]+"    final request = http.MultipartRequest('POST', url);\n"+s[end:]
s=s.replace('final multipartFile = await PlatformMedia.createCloudinaryVideoPart(file);', '''var sent = 0;
    final stream = file.openRead().map((chunk) {
      sent += chunk.length;
      onBytesProgress?.call(sent, length);
      onProgress?.call((sent / length).clamp(0.0, 1.0));
      return chunk;
    });
    final multipartFile = http.MultipartFile('file', stream, length, filename: file.name,
      contentType: MediaType.parse(file.mimeType ?? (resourceType == 'video' ? 'video/mp4' : 'image/jpeg')));''')
p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/lib/features/video_upload/repositories/upload_repository.dart');s=p.read_text(encoding='utf-8')
s="import 'package:http/http.dart' as http;\nexport '../../../core/services/cloudinary_media_service.dart' show CloudinaryMediaUrlBuilder;\n"+s
s=s.replace('    CloudinaryMediaService? cloudinaryService,','    CloudinaryMediaService? cloudinaryService,\n    http.Client? httpClient,',1).replace('cloudinaryService ?? CloudinaryMediaService();','cloudinaryService ?? CloudinaryMediaService(client: httpClient);',1)
pos=s.index('  ///',s.index('class UploadRepository'))
s=s[:pos]+'''  Future<String> uploadVideoToCloudinaryWithBytes({required XFile file, required void Function(double) onProgress, required void Function(int, int) onBytesProgress}) => _cloudinaryService.uploadVideo(file: file, folder: 'vifarm/videos', onProgress: onProgress, onBytesProgress: onBytesProgress);

'''+s[pos:];p.write_text(s,encoding='utf-8')
p=Path('apps/mobile-flutter/lib/features/video_upload/providers/upload_provider.dart');s=p.read_text(encoding='utf-8').replace('  final UploadRepository _repository;','').replace('UploadNotifier(this._repository,','UploadNotifier(UploadRepository repository,').replace('  String get simpleStatusLabel', '  String get simpleUserStatusLabel => simpleStatusLabel;\n  String get simpleStatusLabel');p.write_text(s,encoding='utf-8')
