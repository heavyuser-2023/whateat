import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import '../utils/logger.dart';

class CameraService {
  final ImagePicker _picker = ImagePicker();

  Future<File?> takePicture() async {
    try {
      final XFile? photo = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
        preferredCameraDevice: CameraDevice.rear,
      );

      if (photo == null) return null;

      return await _stageTempImage(File(photo.path));
    } catch (e) {
      AppLogger.error('사진 촬영 중 오류 발생', e);
      return null;
    }
  }

  Future<File?> pickImageFromGallery() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 90,
      );

      if (image == null) return null;

      return await _stageTempImage(File(image.path));
    } catch (e) {
      AppLogger.error('갤러리에서 이미지 선택 중 오류 발생', e);
      return null;
    }
  }

  /// Stages captured/picked image into temporary directory so Documents isn't
  /// polluted with unsaved photos. Saved meals are compressed into
  /// `<documents>/meal_images/` by `MealImageStorage`.
  Future<File> _stageTempImage(File image) async {
    try {
      final Directory tempDir = await getTemporaryDirectory();
      final String fileName = 'capture_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final String filePath = join(tempDir.path, fileName);
      return await image.copy(filePath);
    } catch (e) {
      AppLogger.warning('임시 이미지 복사 실패, 원본 파일 사용: $e');
      return image;
    }
  }
}