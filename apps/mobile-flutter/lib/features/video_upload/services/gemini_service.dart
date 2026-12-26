import 'dart:convert';
import 'dart:typed_data';
import 'package:image_picker/image_picker.dart';
import '../../../core/services/application_api.dart';

class SemanticVideoAnalysis {
  const SemanticVideoAnalysis(
    this.summary,
    this.category,
    this.hashtags,
    this.source,
  );
  final String summary;
  final String category;
  final List<String> hashtags;
  final String source;
}

/// Semantic assistance only. Keys and Gemini calls remain on the Node service.
class GeminiService {
  GeminiService({ApplicationApi? api}) : _api = api ?? ApplicationApi();
  final ApplicationApi _api;
  Future<SemanticVideoAnalysis> analyze(
    Uint8List bytes,
    String mimeType, {
    String description = '',
  }) async {
    if (bytes.isEmpty || bytes.length > 8 * 1024 * 1024)
      throw StateError(
        'AI hỗ trợ tệp tối đa 8 MiB. Hãy nhập hashtag thủ công cho video lớn hơn.',
      );
    final result = await _api.post('/v1/ai/video-analysis', {
      'mimeType': mimeType,
      'data': base64Encode(bytes),
      'description': description,
    }, timeout: const Duration(seconds: 35));
    return SemanticVideoAnalysis(
      result['summary'] as String,
      result['category'] as String,
      List<String>.from(result['hashtags'] as List),
      result['source'] as String,
    );
  }

  Future<SemanticVideoAnalysis> analyzeVideo(
    XFile file, {
    String description = '',
  }) async {
    if (await file.length() > 8 * 1024 * 1024)
      throw StateError(
        'AI hỗ trợ video tối đa 8 MiB. Bạn vẫn có thể đăng video và nhập hashtag thủ công.',
      );
    final mime = file.name.toLowerCase().endsWith('.webm')
        ? 'video/webm'
        : 'video/mp4';
    return analyze(await file.readAsBytes(), mime, description: description);
  }

  Future<String> suggestHashtags(Uint8List imageBytes) async {
    final mime = imageBytes.length > 4 && imageBytes[0] == 137
        ? 'image/png'
        : 'image/jpeg';
    return (await analyze(imageBytes, mime)).hashtags.join(' ');
  }
}
