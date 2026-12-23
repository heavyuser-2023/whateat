import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/meal.dart';
import '../utils/logger.dart';
import '../utils/meal_image_storage.dart';

class BackupExportResult {
  final File file;
  final int mealCount;
  final int imageCount;
  final int fileSizeBytes;

  const BackupExportResult({
    required this.file,
    required this.mealCount,
    required this.imageCount,
    required this.fileSizeBytes,
  });
}

class BackupRestoreResult {
  final int restoredMealsCount;
  final int skippedDuplicatesCount;
  final int restoredImagesCount;
  final int totalInBackupCount;

  const BackupRestoreResult({
    required this.restoredMealsCount,
    required this.skippedDuplicatesCount,
    required this.restoredImagesCount,
    required this.totalInBackupCount,
  });
}

class BackupReminderStatus {
  final bool shouldRemind;
  final DateTime? lastBackupAt;
  final int unbackedUpMealsCount;
  final int totalMealsCount;
  final String message;

  const BackupReminderStatus({
    required this.shouldRemind,
    required this.lastBackupAt,
    required this.unbackedUpMealsCount,
    required this.totalMealsCount,
    required this.message,
  });
}

/// Handles one-click ZIP backup/restore of meal records + photos and
/// periodic backup reminder state.
class MealBackupService {
  static const int backupFormatVersion = 1;
  static const String manifestFileName = 'backup.json';
  static const String imagesDirName = MealImageStorage.mealImagesDirName;

  static const String _lastBackupAtKey = 'whateat_last_backup_at';
  static const String _lastBackupMealCountKey = 'whateat_last_backup_meal_count';
  static const String _reminderDismissedAtKey = 'whateat_backup_reminder_dismissed_at';

  static const int reminderNewMealThreshold = 5;
  static const int reminderIntervalDays = 7;
  static const int reminderSnoozeDays = 3;

  /// Deterministic signature for avoiding duplicate meal rows on repeated restore.
  static String mealDedupeKey(Meal meal) {
    final utcSeconds = meal.date.toUtc().millisecondsSinceEpoch ~/ 1000;
    final normalizedName = meal.name.trim().toLowerCase();
    return '$utcSeconds|$normalizedName|${meal.mealType.storageKey}';
  }

  /// Packs [meals] and their image files into an in-memory ZIP archive containing
  /// `backup.json` and `meal_images/<filename>`.
  static ({Uint8List zipBytes, int imageCount}) createBackupArchive(
    List<Meal> meals, {
    required String documentsDirPath,
    DateTime? now,
  }) {
    final timestamp = now ?? DateTime.now();
    final archive = Archive();
    final usedArchiveNames = <String>{};
    final serializedMeals = <Map<String, dynamic>>[];
    int imageCount = 0;

    for (int i = 0; i < meals.length; i++) {
      final meal = meals[i];
      String archiveImagePath = '';

      Uint8List? imageBytes;
      final resolvedFile = MealImageStorage.resolveImageFileSync(
        meal.imagePath,
        documentsDirPath: documentsDirPath,
      );
      if (resolvedFile != null && resolvedFile.existsSync()) {
        try {
          imageBytes = resolvedFile.readAsBytesSync();
        } catch (e) {
          AppLogger.warning('백업 중 이미지 파일 읽기 실패 (${meal.imagePath}): $e');
        }
      } else if (meal.imageData != null && meal.imageData!.isNotEmpty) {
        imageBytes = Uint8List.fromList(meal.imageData!);
      }

      if (imageBytes != null && imageBytes.isNotEmpty) {
        final rawBaseName = meal.imagePath.isNotEmpty
            ? p.basename(meal.imagePath.replaceAll('\\', '/'))
            : '';
        final baseName = _sanitizeFileName(
          rawBaseName,
          fallback: 'meal_${i}_${meal.date.millisecondsSinceEpoch}.jpg',
        );
        final uniqueFileName = _ensureUniqueArchiveName(baseName, usedArchiveNames);
        archiveImagePath = '$imagesDirName/$uniqueFileName';
        archive.addFile(ArchiveFile.bytes(archiveImagePath, imageBytes));
        imageCount++;
      }

      serializedMeals.add({
        'name': meal.name,
        'description': meal.description,
        'imagePath': archiveImagePath,
        'date': meal.date.toIso8601String(),
        'healthConditions': meal.healthConditions,
        'compatibilityScore': meal.compatibilityScore,
        'mealType': meal.mealType.storageKey,
        'memo': meal.memo,
      });
    }

    final manifest = {
      'app': 'What Eat',
      'version': backupFormatVersion,
      'exportedAt': timestamp.toIso8601String(),
      'mealCount': meals.length,
      'imageCount': imageCount,
      'meals': serializedMeals,
    };

    final manifestBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(manifest),
    );
    archive.addFile(ArchiveFile.bytes(manifestFileName, manifestBytes));

    final encoded = ZipEncoder().encode(archive);
    return (
      zipBytes: Uint8List.fromList(encoded),
      imageCount: imageCount,
    );
  }

  /// Creates a timestamped ZIP backup file in temporary storage ready for OS share sheet.
  static Future<BackupExportResult> exportBackupZipFile(
    List<Meal> meals, {
    String? documentsDirPath,
    String? outputDirPath,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    final docsPath = documentsDirPath ?? await MealImageStorage.getDocumentsDirPath();
    final outDirPath = outputDirPath ?? (await getTemporaryDirectory()).path;

    final packed = createBackupArchive(
      meals,
      documentsDirPath: docsPath,
      now: timestamp,
    );

    final fileName =
        'whateat_backup_${DateFormat('yyyyMMdd_HHmmss').format(timestamp)}.zip';
    final targetFile = File(p.join(outDirPath, fileName));
    await targetFile.writeAsBytes(packed.zipBytes, flush: true);

    AppLogger.info(
      '백업 ZIP 생성 완료: ${targetFile.path} '
      '(식사 ${meals.length}건, 이미지 ${packed.imageCount}장, ${packed.zipBytes.length} bytes)',
    );

    return BackupExportResult(
      file: targetFile,
      mealCount: meals.length,
      imageCount: packed.imageCount,
      fileSizeBytes: packed.zipBytes.length,
    );
  }

  /// Parses [zipBytes], extracts images into `<documentsDirPath>/meal_images/`,
  /// and inserts non-duplicate meals via [insertMeal].
  static Future<BackupRestoreResult> restoreFromBackupZipBytes(
    Uint8List zipBytes, {
    required List<Meal> existingMeals,
    required String documentsDirPath,
    required Future<int> Function(Meal meal) insertMeal,
  }) async {
    if (zipBytes.isEmpty) {
      throw const FormatException('선택한 백업 파일이 비어 있습니다.');
    }

    Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(zipBytes);
    } catch (_) {
      throw const FormatException('ZIP 형식을 읽을 수 없습니다. 올바른 백업 파일인지 확인해주세요.');
    }

    ArchiveFile? manifestFile;
    final archiveFilesByPath = <String, ArchiveFile>{};
    final archiveFilesByBaseName = <String, ArchiveFile>{};

    for (final entry in archive) {
      if (!entry.isFile) continue;
      final normalized = _normalizeArchivePath(entry.name);
      if (normalized == null) continue;

      if (normalized == manifestFileName ||
          p.posix.basename(normalized) == manifestFileName) {
        manifestFile ??= entry;
      } else {
        archiveFilesByPath[normalized] = entry;
        final baseName = p.posix.basename(normalized);
        if (baseName.isNotEmpty) {
          archiveFilesByBaseName.putIfAbsent(baseName, () => entry);
        }
      }
    }

    if (manifestFile == null) {
      throw const FormatException(
        '유효한 What Eat 백업 파일이 아닙니다 (backup.json 없음).',
      );
    }

    final manifestBytes = manifestFile.readBytes();
    if (manifestBytes == null || manifestBytes.isEmpty) {
      throw const FormatException('백업 메타데이터(backup.json)가 비어 있습니다.');
    }

    dynamic decodedJson;
    try {
      decodedJson = jsonDecode(utf8.decode(manifestBytes));
    } catch (_) {
      throw const FormatException('백업 데이터(JSON) 형식이 손상되었습니다.');
    }

    if (decodedJson is! Map<String, dynamic> || decodedJson['meals'] is! List) {
      throw const FormatException('백업 파일에 식사 목록(meals)이 포함되어 있지 않습니다.');
    }

    final rawMeals = decodedJson['meals'] as List;
    final imagesDir = Directory(p.join(documentsDirPath, imagesDirName));
    if (!await imagesDir.exists()) {
      await imagesDir.create(recursive: true);
    }

    final existingKeys = existingMeals.map(mealDedupeKey).toSet();
    int restoredMealsCount = 0;
    int skippedDuplicatesCount = 0;
    int restoredImagesCount = 0;

    for (int i = 0; i < rawMeals.length; i++) {
      final rawItem = rawMeals[i];
      if (rawItem is! Map) continue;

      final mealMap = Map<String, dynamic>.from(rawItem);
      mealMap.remove('id');
      mealMap.remove('imageData');

      final parsedMeal = Meal.fromMap(mealMap);
      final dedupeKey = mealDedupeKey(parsedMeal);

      if (existingKeys.contains(dedupeKey)) {
        skippedDuplicatesCount++;
        continue;
      }

      String restoredImagePath = '';
      final requestedPath = _normalizeArchivePath(parsedMeal.imagePath);
      ArchiveFile? imageEntry;
      if (requestedPath != null && requestedPath.isNotEmpty) {
        imageEntry = archiveFilesByPath[requestedPath] ??
            archiveFilesByBaseName[p.posix.basename(requestedPath)];
      }

      if (imageEntry != null) {
        final imageBytes = imageEntry.readBytes();
        if (imageBytes != null && imageBytes.isNotEmpty) {
          final safeFileName = _sanitizeFileName(
            p.posix.basename(imageEntry.name.replaceAll('\\', '/')),
            fallback: 'restored_${parsedMeal.date.millisecondsSinceEpoch}_$i.jpg',
          );
          final finalFileName = _resolveNonCollidingFileName(
            imagesDir.path,
            safeFileName,
          );
          final targetFile = File(p.join(imagesDir.path, finalFileName));
          await targetFile.writeAsBytes(imageBytes, flush: true);
          restoredImagePath = p.join(imagesDirName, finalFileName);
          restoredImagesCount++;
        }
      }

      final mealToInsert = Meal(
        name: parsedMeal.name,
        description: parsedMeal.description,
        imagePath: restoredImagePath,
        date: parsedMeal.date,
        healthConditions: parsedMeal.healthConditions,
        compatibilityScore: parsedMeal.compatibilityScore,
        mealType: parsedMeal.mealType,
        memo: parsedMeal.memo,
      );

      final insertedId = await insertMeal(mealToInsert);
      if (insertedId >= 0) {
        existingKeys.add(dedupeKey);
        restoredMealsCount++;
      }
    }

    AppLogger.info(
      '백업 복원 완료: 복원 $restoredMealsCount건, 중복 건너뜀 $skippedDuplicatesCount건, '
      '이미지 $restoredImagesCount장',
    );

    return BackupRestoreResult(
      restoredMealsCount: restoredMealsCount,
      skippedDuplicatesCount: skippedDuplicatesCount,
      restoredImagesCount: restoredImagesCount,
      totalInBackupCount: rawMeals.length,
    );
  }

  /// Pure reminder evaluation logic for testing and UI display.
  static BackupReminderStatus evaluateBackupReminder(
    List<Meal> meals, {
    DateTime? lastBackupAt,
    DateTime? dismissedAt,
    DateTime? now,
  }) {
    final reference = now ?? DateTime.now();
    if (meals.isEmpty) {
      return BackupReminderStatus(
        shouldRemind: false,
        lastBackupAt: lastBackupAt,
        unbackedUpMealsCount: 0,
        totalMealsCount: 0,
        message: '',
      );
    }

    final unbackedUpCount = lastBackupAt == null
        ? meals.length
        : meals.where((m) => m.date.isAfter(lastBackupAt)).length;

    if (unbackedUpCount == 0) {
      return BackupReminderStatus(
        shouldRemind: false,
        lastBackupAt: lastBackupAt,
        unbackedUpMealsCount: 0,
        totalMealsCount: meals.length,
        message: '',
      );
    }

    if (dismissedAt != null &&
        reference.difference(dismissedAt).inDays < reminderSnoozeDays) {
      return BackupReminderStatus(
        shouldRemind: false,
        lastBackupAt: lastBackupAt,
        unbackedUpMealsCount: unbackedUpCount,
        totalMealsCount: meals.length,
        message: '',
      );
    }

    if (lastBackupAt == null && unbackedUpCount >= reminderNewMealThreshold) {
      return BackupReminderStatus(
        shouldRemind: true,
        lastBackupAt: null,
        unbackedUpMealsCount: unbackedUpCount,
        totalMealsCount: meals.length,
        message: '식사 기록 $unbackedUpCount건이 아직 백업되지 않았어요. 파일로 백업해 안전하게 보관하세요.',
      );
    }

    if (lastBackupAt != null && unbackedUpCount >= reminderNewMealThreshold) {
      return BackupReminderStatus(
        shouldRemind: true,
        lastBackupAt: lastBackupAt,
        unbackedUpMealsCount: unbackedUpCount,
        totalMealsCount: meals.length,
        message: '마지막 백업 이후 새 기록 $unbackedUpCount건이 쌓였어요. 백업을 업데이트해 두세요.',
      );
    }

    if (lastBackupAt != null &&
        reference.difference(lastBackupAt).inDays >= reminderIntervalDays) {
      final daysPassed = reference.difference(lastBackupAt).inDays;
      return BackupReminderStatus(
        shouldRemind: true,
        lastBackupAt: lastBackupAt,
        unbackedUpMealsCount: unbackedUpCount,
        totalMealsCount: meals.length,
        message: '마지막 백업 후 $daysPassed일이 지났어요. 새 기록 $unbackedUpCount건을 백업해보세요.',
      );
    }

    return BackupReminderStatus(
      shouldRemind: false,
      lastBackupAt: lastBackupAt,
      unbackedUpMealsCount: unbackedUpCount,
      totalMealsCount: meals.length,
      message: '',
    );
  }

  static Future<DateTime?> getLastBackupAt() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_lastBackupAtKey);
    if (raw == null || raw.isEmpty) return null;
    return DateTime.tryParse(raw);
  }

  static Future<BackupReminderStatus> getBackupReminderStatus(
    List<Meal> meals, {
    DateTime? now,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final lastBackupRaw = prefs.getString(_lastBackupAtKey);
    final dismissedRaw = prefs.getString(_reminderDismissedAtKey);

    final lastBackupAt =
        lastBackupRaw != null ? DateTime.tryParse(lastBackupRaw) : null;
    final dismissedAt =
        dismissedRaw != null ? DateTime.tryParse(dismissedRaw) : null;

    return evaluateBackupReminder(
      meals,
      lastBackupAt: lastBackupAt,
      dismissedAt: dismissedAt,
      now: now,
    );
  }

  static Future<void> markBackupCompleted({
    required int mealCount,
    DateTime? now,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final timestamp = (now ?? DateTime.now()).toIso8601String();
    await prefs.setString(_lastBackupAtKey, timestamp);
    await prefs.setInt(_lastBackupMealCountKey, mealCount);
    await prefs.remove(_reminderDismissedAtKey);
  }

  static Future<void> dismissBackupReminder({DateTime? now}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _reminderDismissedAtKey,
      (now ?? DateTime.now()).toIso8601String(),
    );
  }

  static String? _normalizeArchivePath(String rawPath) {
    if (rawPath.isEmpty) return null;
    final unified = rawPath.replaceAll('\\', '/').trim();
    final parts = unified
        .split('/')
        .where((segment) => segment.isNotEmpty && segment != '.')
        .toList();
    if (parts.isEmpty || parts.contains('..')) {
      return null;
    }
    return parts.join('/');
  }

  static String _sanitizeFileName(String raw, {required String fallback}) {
    final cleaned = raw.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_').trim();
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return fallback;
    }
    if (!cleaned.contains('.')) {
      return '$cleaned.jpg';
    }
    return cleaned;
  }

  static String _ensureUniqueArchiveName(
    String candidate,
    Set<String> usedNames,
  ) {
    if (usedNames.add(candidate)) return candidate;
    final ext = p.extension(candidate);
    final stem = p.basenameWithoutExtension(candidate);
    int counter = 1;
    while (true) {
      final next = '${stem}_$counter$ext';
      if (usedNames.add(next)) return next;
      counter++;
    }
  }

  static String _resolveNonCollidingFileName(String dirPath, String candidate) {
    if (!File(p.join(dirPath, candidate)).existsSync()) {
      return candidate;
    }
    final ext = p.extension(candidate);
    final stem = p.basenameWithoutExtension(candidate);
    int counter = 1;
    while (true) {
      final next = '${stem}_restored_$counter$ext';
      if (!File(p.join(dirPath, next)).existsSync()) {
        return next;
      }
      counter++;
    }
  }
}
