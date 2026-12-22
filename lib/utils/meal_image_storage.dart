import 'dart:io';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../utils/logger.dart';

/// Stores meal photos as compressed JPEGs under `<documents>/meal_images/`
/// and persists only the relative path (e.g. `meal_images/173...jpg`) so paths
/// remain valid across iOS container UUID changes on app updates.
class MealImageStorage {
  static const String mealImagesDirName = 'meal_images';
  static const int defaultMaxDimension = 1080;
  static const int defaultQuality = 78;

  static Future<String> getDocumentsDirPath() async {
    final dir = await getApplicationDocumentsDirectory();
    return dir.path;
  }

  /// Compresses [sourceFile] and stores it inside `<documents>/meal_images/`.
  /// Returns the relative path (`meal_images/<filename>.jpg`).
  static Future<String> saveCompressedMealImage(
    File sourceFile, {
    String? documentsDirPath,
    DateTime? now,
  }) async {
    final baseDirPath = documentsDirPath ?? await getDocumentsDirPath();
    final imagesDir = Directory(p.join(baseDirPath, mealImagesDirName));
    if (!await imagesDir.exists()) {
      await imagesDir.create(recursive: true);
    }

    final timestamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
    final fileName = '$timestamp.jpg';
    final targetPath = p.join(imagesDir.path, fileName);
    final relativePath = p.join(mealImagesDirName, fileName);

    try {
      final compressed = await FlutterImageCompress.compressAndGetFile(
        sourceFile.absolute.path,
        targetPath,
        minWidth: defaultMaxDimension,
        minHeight: defaultMaxDimension,
        quality: defaultQuality,
        format: CompressFormat.jpeg,
      );

      if (compressed != null && await File(compressed.path).exists()) {
        final size = await File(compressed.path).length();
        AppLogger.info('Saved compressed meal image: $relativePath ($size bytes)');
        return relativePath;
      }
    } catch (e) {
      AppLogger.warning('Image compression failed, falling back to file copy: $e');
    }

    await sourceFile.copy(targetPath);
    final size = await File(targetPath).length();
    AppLogger.info('Saved meal image copy: $relativePath ($size bytes)');
    return relativePath;
  }

  /// Resolves a stored relative or legacy absolute [storedPath] into a [File].
  /// For legacy iOS absolute paths whose container UUID changed after an app
  /// update, falls back to `<documentsDirPath>/meal_images/<basename>`.
  static File? resolveImageFileSync(
    String storedPath, {
    required String documentsDirPath,
  }) {
    if (storedPath.isEmpty) return null;

    if (!p.isAbsolute(storedPath)) {
      final candidate = File(p.join(documentsDirPath, storedPath));
      return candidate.existsSync() ? candidate : null;
    }

    final directFile = File(storedPath);
    if (directFile.existsSync()) {
      return directFile;
    }

    // Legacy iOS absolute path recovery when container UUID changes
    final fileName = p.basename(storedPath);
    if (fileName.isNotEmpty) {
      final recovered = File(p.join(documentsDirPath, mealImagesDirName, fileName));
      if (recovered.existsSync()) {
        return recovered;
      }
    }

    return null;
  }

  static Future<File?> resolveImageFile(
    String storedPath, {
    String? documentsDirPath,
  }) async {
    if (storedPath.isEmpty) return null;
    final baseDirPath = documentsDirPath ?? await getDocumentsDirPath();
    return resolveImageFileSync(storedPath, documentsDirPath: baseDirPath);
  }

  static Future<void> deleteImageFile(
    String storedPath, {
    String? documentsDirPath,
  }) async {
    if (storedPath.isEmpty) return;
    try {
      final file = await resolveImageFile(
        storedPath,
        documentsDirPath: documentsDirPath,
      );
      if (file != null && await file.exists()) {
        await file.delete();
        AppLogger.info('Deleted local meal image: ${file.path}');
      }
    } catch (e) {
      AppLogger.error('Failed to delete local meal image ($storedPath)', e);
    }
  }
}
