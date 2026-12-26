import 'dart:io';

import 'package:firebase_storage/firebase_storage.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';

Future<VideoPlayerController> createVideoPreview(XFile file) async {
  return VideoPlayerController.file(File(file.path));
}

Future<http.MultipartFile> createCloudinaryVideoPart(XFile file) async {
  if (file.path.isNotEmpty && File(file.path).existsSync()) {
    return http.MultipartFile.fromPath('file', file.path, filename: file.name);
  }
  final bytes = await file.readAsBytes();
  return http.MultipartFile.fromBytes('file', bytes, filename: file.name.isNotEmpty ? file.name : 'upload.bin');
}

Future<TaskSnapshot> uploadToFirebaseStorage({
  required Reference reference,
  required XFile file,
  SettableMetadata? metadata,
}) async {
  return reference.putData(await file.readAsBytes(), metadata);
}
