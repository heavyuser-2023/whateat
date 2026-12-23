import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:what_eat/models/food_analysis_result.dart';
import 'package:what_eat/models/meal.dart';
import 'package:what_eat/services/diet_pdf_service.dart';
import 'package:what_eat/services/meal_backup_service.dart';

/// Minimal valid 1x1 PNG image bytes for testing PDF image embedding and backup I/O.
final Uint8List _validPngBytes = Uint8List.fromList(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  ),
);

void main() {
  group('MealBackupService ZIP backup & restore', () {
    late Directory sourceDocsDir;
    late Directory restoreDocsDir;

    setUp(() async {
      sourceDocsDir = await Directory.systemTemp.createTemp('whateat_src_docs_');
      restoreDocsDir = await Directory.systemTemp.createTemp('whateat_dst_docs_');
    });

    tearDown(() async {
      if (await sourceDocsDir.exists()) {
        await sourceDocsDir.delete(recursive: true);
      }
      if (await restoreDocsDir.exists()) {
        await restoreDocsDir.delete(recursive: true);
      }
    });

    test('exports meals + disk images + legacy BLOBs and restores cleanly', () async {
      final imagesDir = Directory(p.join(sourceDocsDir.path, 'meal_images'));
      await imagesDir.create(recursive: true);
      final photoFile = File(p.join(imagesDir.path, '1730000000000.jpg'));
      await photoFile.writeAsBytes(_validPngBytes, flush: true);

      final meals = [
        Meal(
          id: 1,
          name: '연어 샐러드',
          description: '오메가3가 풍부해 심혈관 건강에 좋습니다.',
          imagePath: 'meal_images/1730000000000.jpg',
          date: DateTime(2026, 12, 20, 12, 30),
          healthConditions: const ['당뇨병', '고혈압'],
          compatibilityScore: 0.92,
          mealType: MealType.lunch,
          memo: '드레싱 절반만 사용',
        ),
        Meal(
          id: 2,
          name: '현미 비빔밥',
          description: '식이섬유가 풍부하고 포만감이 오래갑니다.',
          imagePath: '',
          imageData: _validPngBytes.toList(),
          date: DateTime(2026, 12, 21, 19, 0),
          healthConditions: const ['당뇨병'],
          compatibilityScore: 0.85,
          mealType: MealType.dinner,
          memo: '고추장 조금만',
        ),
      ];

      final packed = MealBackupService.createBackupArchive(
        meals,
        documentsDirPath: sourceDocsDir.path,
        now: DateTime(2026, 12, 22, 10, 0),
      );

      expect(packed.zipBytes, isNotEmpty);
      expect(packed.imageCount, 2);

      // Verify manifest structure inside archive
      final archive = ZipDecoder().decodeBytes(packed.zipBytes);
      final manifestEntry = archive.firstWhere((f) => f.name == 'backup.json');
      final manifestJson = jsonDecode(utf8.decode(manifestEntry.readBytes()!))
          as Map<String, dynamic>;
      expect(manifestJson['version'], MealBackupService.backupFormatVersion);
      expect(manifestJson['mealCount'], 2);
      expect(manifestJson['imageCount'], 2);

      // Restore into a brand-new documents directory
      final restoredMeals = <Meal>[];
      int nextId = 1;
      final restoreResult = await MealBackupService.restoreFromBackupZipBytes(
        packed.zipBytes,
        existingMeals: const [],
        documentsDirPath: restoreDocsDir.path,
        insertMeal: (meal) async {
          restoredMeals.add(meal.copyWith(id: nextId));
          return nextId++;
        },
      );

      expect(restoreResult.totalInBackupCount, 2);
      expect(restoreResult.restoredMealsCount, 2);
      expect(restoreResult.skippedDuplicatesCount, 0);
      expect(restoreResult.restoredImagesCount, 2);
      expect(restoredMeals.length, 2);

      expect(restoredMeals[0].name, '연어 샐러드');
      expect(restoredMeals[0].mealType, MealType.lunch);
      expect(restoredMeals[0].compatibilityScore, 0.92);
      expect(restoredMeals[0].memo, '드레싱 절반만 사용');
      expect(restoredMeals[0].healthConditions, ['당뇨병', '고혈압']);
      expect(
        File(p.join(restoreDocsDir.path, restoredMeals[0].imagePath)).existsSync(),
        isTrue,
      );
      expect(
        File(p.join(restoreDocsDir.path, restoredMeals[1].imagePath)).existsSync(),
        isTrue,
      );

      // Restoring the same ZIP a second time skips duplicates
      final secondResult = await MealBackupService.restoreFromBackupZipBytes(
        packed.zipBytes,
        existingMeals: restoredMeals,
        documentsDirPath: restoreDocsDir.path,
        insertMeal: (meal) async {
          fail('Duplicate meal should not be inserted');
        },
      );
      expect(secondResult.restoredMealsCount, 0);
      expect(secondResult.skippedDuplicatesCount, 2);
      expect(secondResult.restoredImagesCount, 0);
    });

    test('avoids overwriting existing image files on filename collision', () async {
      final srcImages = Directory(p.join(sourceDocsDir.path, 'meal_images'));
      await srcImages.create(recursive: true);
      await File(p.join(srcImages.path, 'photo.jpg'))
          .writeAsBytes(_validPngBytes, flush: true);

      final dstImages = Directory(p.join(restoreDocsDir.path, 'meal_images'));
      await dstImages.create(recursive: true);
      final existingPhoto = File(p.join(dstImages.path, 'photo.jpg'));
      await existingPhoto.writeAsBytes([1, 2, 3, 4], flush: true);

      final packed = MealBackupService.createBackupArchive(
        [
          Meal(
            name: '닭가슴살 샐러드',
            description: '고단백 저지방 식단',
            imagePath: 'meal_images/photo.jpg',
            date: DateTime(2026, 12, 22, 13, 0),
            healthConditions: const ['살빼기'],
            mealType: MealType.lunch,
          ),
        ],
        documentsDirPath: sourceDocsDir.path,
      );

      final inserted = <Meal>[];
      final result = await MealBackupService.restoreFromBackupZipBytes(
        packed.zipBytes,
        existingMeals: const [],
        documentsDirPath: restoreDocsDir.path,
        insertMeal: (meal) async {
          inserted.add(meal);
          return 1;
        },
      );

      expect(result.restoredMealsCount, 1);
      expect(result.restoredImagesCount, 1);
      expect(existingPhoto.readAsBytesSync(), [1, 2, 3, 4]);
      expect(inserted.single.imagePath, isNot('meal_images/photo.jpg'));
      expect(
        File(p.join(restoreDocsDir.path, inserted.single.imagePath)).existsSync(),
        isTrue,
      );
    });

    test('throws FormatException for invalid ZIP or missing backup.json', () async {
      expect(
        () => MealBackupService.restoreFromBackupZipBytes(
          Uint8List.fromList([1, 2, 3, 4, 5]),
          existingMeals: const [],
          documentsDirPath: restoreDocsDir.path,
          insertMeal: (_) async => 1,
        ),
        throwsA(isA<FormatException>()),
      );

      final emptyZip = Archive()
        ..addFile(ArchiveFile.bytes('other.txt', utf8.encode('hello')));
      final encoded = Uint8List.fromList(ZipEncoder().encode(emptyZip));

      expect(
        () => MealBackupService.restoreFromBackupZipBytes(
          encoded,
          existingMeals: const [],
          documentsDirPath: restoreDocsDir.path,
          insertMeal: (_) async => 1,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('MealBackupService backup reminder evaluation', () {
    final now = DateTime(2026, 12, 22, 18, 0);

    List<Meal> makeMeals(int count, {required DateTime start}) {
      return List.generate(
        count,
        (i) => Meal(
          name: '식사 $i',
          description: '설명 $i',
          imagePath: '',
          date: start.add(Duration(hours: i)),
          healthConditions: const ['당뇨병'],
        ),
      );
    }

    test('does not remind when no meals or fewer than 5 unbacked-up meals', () {
      expect(
        MealBackupService.evaluateBackupReminder(const [], now: now).shouldRemind,
        isFalse,
      );
      expect(
        MealBackupService.evaluateBackupReminder(
          makeMeals(4, start: DateTime(2026, 12, 20, 8, 0)),
          now: now,
        ).shouldRemind,
        isFalse,
      );
    });

    test('reminds when 5+ meals have never been backed up', () {
      final status = MealBackupService.evaluateBackupReminder(
        makeMeals(5, start: DateTime(2026, 12, 20, 8, 0)),
        now: now,
      );
      expect(status.shouldRemind, isTrue);
      expect(status.unbackedUpMealsCount, 5);
    });

    test('reminds when >= 7 days passed since last backup with new meals', () {
      final lastBackup = DateTime(2026, 12, 14, 10, 0);
      final status = MealBackupService.evaluateBackupReminder(
        makeMeals(1, start: DateTime(2026, 12, 21, 12, 0)),
        lastBackupAt: lastBackup,
        now: now,
      );
      expect(status.shouldRemind, isTrue);
      expect(status.unbackedUpMealsCount, 1);
    });

    test('does not remind when all meals are already backed up or snoozed', () {
      final lastBackup = DateTime(2026, 12, 22, 17, 0);
      final alreadyBackedUp = MealBackupService.evaluateBackupReminder(
        makeMeals(6, start: DateTime(2026, 12, 20, 8, 0)),
        lastBackupAt: lastBackup,
        now: now,
      );
      expect(alreadyBackedUp.shouldRemind, isFalse);

      final snoozed = MealBackupService.evaluateBackupReminder(
        makeMeals(6, start: DateTime(2026, 12, 20, 8, 0)),
        dismissedAt: DateTime(2026, 12, 21, 18, 0),
        now: now,
      );
      expect(snoozed.shouldRemind, isFalse);
    });
  });

  group('DietPdfService Korean PDF generation', () {
    late Uint8List regularFontBytes;
    late Uint8List boldFontBytes;
    late Directory docsDir;

    setUpAll(() {
      regularFontBytes =
          File(DietPdfService.regularFontAssetPath).readAsBytesSync();
      boldFontBytes =
          File(DietPdfService.boldFontAssetPath).readAsBytesSync();
    });

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('whateat_pdf_docs_');
    });

    tearDown(() async {
      if (await docsDir.exists()) {
        await docsDir.delete(recursive: true);
      }
    });

    test('filters meals accurately by DietReportPeriod', () {
      final reference = DateTime(2026, 12, 22, 15, 0);
      final meals = [
        Meal(
          name: '오늘 식사',
          description: '',
          imagePath: '',
          date: DateTime(2026, 12, 22, 12, 0),
          healthConditions: const [],
        ),
        Meal(
          name: '15일 전 식사',
          description: '',
          imagePath: '',
          date: DateTime(2026, 12, 7, 12, 0),
          healthConditions: const [],
        ),
        Meal(
          name: '45일 전 식사',
          description: '',
          imagePath: '',
          date: DateTime(2026, 11, 7, 12, 0),
          healthConditions: const [],
        ),
      ];

      expect(
        DietPdfService.filterMealsForPeriod(
          meals,
          DietReportPeriod.last7Days,
          now: reference,
        ).length,
        1,
      );
      expect(
        DietPdfService.filterMealsForPeriod(
          meals,
          DietReportPeriod.last30Days,
          now: reference,
        ).length,
        2,
      );
      expect(
        DietPdfService.filterMealsForPeriod(
          meals,
          DietReportPeriod.all,
          now: reference,
        ).length,
        3,
      );
    });

    test('generates valid Korean period report PDF with valid and corrupt images', () async {
      final imagesDir = Directory(p.join(docsDir.path, 'meal_images'));
      await imagesDir.create(recursive: true);
      await File(p.join(imagesDir.path, 'valid.png'))
          .writeAsBytes(_validPngBytes, flush: true);
      await File(p.join(imagesDir.path, 'corrupt.jpg'))
          .writeAsBytes([0xFF, 0xD8, 0xFF, 0x00, 0x01, 0x02], flush: true);

      final meals = [
        Meal(
          name: '닭가슴살 현미 도시락',
          description: '단백질과 복합 탄수화물 균형이 우수합니다.',
          imagePath: 'meal_images/valid.png',
          date: DateTime(2026, 12, 22, 12, 15),
          healthConditions: const ['당뇨병', '고혈압'],
          compatibilityScore: 0.91,
          mealType: MealType.lunch,
          memo: '국물 남기고 채소 위주로 섭취',
        ),
        Meal(
          name: '된장찌개 정식',
          description: '나트륨 섭취에 유의하여 국물은 적게 드세요.',
          imagePath: 'meal_images/corrupt.jpg',
          date: DateTime(2026, 12, 21, 19, 30),
          healthConditions: const ['고혈압'],
          compatibilityScore: 0.68,
          mealType: MealType.dinner,
        ),
      ];

      final pdfBytes = await DietPdfService.generatePeriodReportPdf(
        meals: meals,
        periodLabel: '최근 7일',
        documentsDirPath: docsDir.path,
        regularFontBytes: regularFontBytes,
        boldFontBytes: boldFontBytes,
        now: DateTime(2026, 12, 22, 20, 0),
      );

      expect(pdfBytes.length, greaterThan(1000));
      expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
      expect(
        latin1.decode(pdfBytes.sublist(pdfBytes.length - 32)),
        contains('%%EOF'),
      );
    });

    test('generates valid single meal PDF and AI analysis result PDF', () async {
      final meal = Meal(
        name: '두부 샐러드',
        description: '식물성 단백질이 풍부하고 혈당 상승이 완만합니다.',
        imagePath: '',
        imageData: _validPngBytes.toList(),
        date: DateTime(2026, 12, 22, 8, 30),
        healthConditions: const ['당뇨병'],
        compatibilityScore: 0.95,
        mealType: MealType.breakfast,
        memo: '아침 식사로 든든함',
      );

      final singlePdf = await DietPdfService.generateSingleMealPdf(
        meal: meal,
        documentsDirPath: docsDir.path,
        regularFontBytes: regularFontBytes,
        boldFontBytes: boldFontBytes,
      );
      expect(ascii.decode(singlePdf.sublist(0, 5)), '%PDF-');

      final analysis = FoodAnalysisResult(
        recognizedFood: '한식당 점심 메뉴판 (불고기, 고등어구이, 김치찌개)',
        evaluation: '고혈압과 당뇨병 관리를 위해 저염·고단백 생선구이 메뉴를 우선 권장합니다.',
        recommendations: [
          FoodRecommendation(
            name: '고등어구이 정식',
            description: '오메가-3 지방산이 풍부하며 국물 요리보다 나트륨 함량이 낮습니다.',
            compatibilityScore: 0.89,
            source: '대한당뇨병학회 임상진료지침',
          ),
          FoodRecommendation(
            name: '청국장 정식',
            description: '발효 콩 단백질과 식이섬유가 풍부하나 국물 섭취량을 조절하세요.',
            compatibilityScore: 0.74,
            source: '질병관리청 국가건강정보포털',
          ),
        ],
      );

      final analysisPdf = await DietPdfService.generateAnalysisResultPdf(
        analysisResult: analysis,
        healthConditions: const ['당뇨병', '고혈압'],
        imageBytes: _validPngBytes,
        selectedFoodNames: const {'고등어구이 정식'},
        regularFontBytes: regularFontBytes,
        boldFontBytes: boldFontBytes,
      );
      expect(analysisPdf.length, greaterThan(1000));
      expect(ascii.decode(analysisPdf.sublist(0, 5)), '%PDF-');
    });
  });
}
