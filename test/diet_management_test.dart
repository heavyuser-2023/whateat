import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:what_eat/models/diet_summary.dart';
import 'package:what_eat/models/meal.dart';
import 'package:what_eat/services/prompt_config.dart';
import 'package:what_eat/utils/meal_image_storage.dart';
import 'package:what_eat/widgets/weekly_diet_summary_card.dart';

void main() {
  group('Meal & MealType serialization', () {
    test('infers MealType from hour of day', () {
      expect(MealType.inferFromDateTime(DateTime(2026, 12, 22, 8, 0)), MealType.breakfast);
      expect(MealType.inferFromDateTime(DateTime(2026, 12, 22, 12, 30)), MealType.lunch);
      expect(MealType.inferFromDateTime(DateTime(2026, 12, 22, 19, 0)), MealType.dinner);
      expect(MealType.inferFromDateTime(DateTime(2026, 12, 22, 23, 15)), MealType.snack);
    });

    test('roundtrips Meal with compatibilityScore, mealType, and memo', () {
      final meal = Meal(
        id: 7,
        name: '연어 포케',
        description: '오메가-3가 풍부합니다.',
        imagePath: 'meal_images/12345.jpg',
        date: DateTime(2026, 12, 22, 12, 15),
        healthConditions: ['고지혈증', '고혈압'],
        compatibilityScore: 0.91,
        mealType: MealType.lunch,
        memo: '드레싱은 절반만 사용',
      );

      final restored = Meal.fromMap(meal.toMap());
      expect(restored.id, 7);
      expect(restored.name, '연어 포케');
      expect(restored.imagePath, 'meal_images/12345.jpg');
      expect(restored.compatibilityScore, 0.91);
      expect(restored.mealType, MealType.lunch);
      expect(restored.memo, '드레싱은 절반만 사용');
      expect(restored.healthConditions, ['고지혈증', '고혈압']);
    });

    test('handles legacy SQLite rows missing v5 columns gracefully', () {
      final legacyRow = {
        'id': 1,
        'name': '비빔밥',
        'description': '채소 위주 식단',
        'imagePath': '/var/mobile/old/meal_images/1.jpg',
        'date': '2026-12-22T18:30:00.000',
        'healthConditions': '["당뇨"]',
      };

      final meal = Meal.fromMap(legacyRow);
      expect(meal.compatibilityScore, isNull);
      expect(meal.mealType, MealType.dinner);
      expect(meal.memo, '');
    });
  });

  group('MealImageStorage path resolution', () {
    late Directory tempDocsDir;

    setUp(() async {
      tempDocsDir = await Directory.systemTemp.createTemp('whateat_test_');
      final mealDir = Directory(p.join(tempDocsDir.path, 'meal_images'));
      await mealDir.create(recursive: true);
      await File(p.join(mealDir.path, 'photo_1.jpg')).writeAsBytes([1, 2, 3, 4]);
    });

    tearDown(() async {
      if (await tempDocsDir.exists()) {
        await tempDocsDir.delete(recursive: true);
      }
    });

    test('resolves stored relative path under documents directory', () {
      final resolved = MealImageStorage.resolveImageFileSync(
        'meal_images/photo_1.jpg',
        documentsDirPath: tempDocsDir.path,
      );
      expect(resolved, isNotNull);
      expect(resolved!.existsSync(), isTrue);
    });

    test('recovers legacy iOS absolute path when container UUID changes', () {
      final resolved = MealImageStorage.resolveImageFileSync(
        '/var/mobile/Containers/Data/Application/OLD-UUID/Documents/meal_images/photo_1.jpg',
        documentsDirPath: tempDocsDir.path,
      );
      expect(resolved, isNotNull);
      expect(resolved!.path, p.join(tempDocsDir.path, 'meal_images', 'photo_1.jpg'));
    });

    test('deletes stored relative image cleanly', () async {
      await MealImageStorage.deleteImageFile(
        'meal_images/photo_1.jpg',
        documentsDirPath: tempDocsDir.path,
      );
      final resolved = MealImageStorage.resolveImageFileSync(
        'meal_images/photo_1.jpg',
        documentsDirPath: tempDocsDir.path,
      );
      expect(resolved, isNull);
    });
  });

  group('WeeklyDietSummary calculation', () {
    test('aggregates 7-day counts, average score, meal types, and top foods', () {
      final now = DateTime(2026, 12, 22, 15, 0);
      final meals = [
        Meal(
          id: 1,
          name: '비빔밥',
          description: '좋음',
          imagePath: '',
          date: DateTime(2026, 12, 22, 12, 0),
          healthConditions: ['고혈압'],
          compatibilityScore: 0.9,
          mealType: MealType.lunch,
        ),
        Meal(
          id: 2,
          name: '그릭요거트, 견과류',
          description: '아침',
          imagePath: '',
          date: DateTime(2026, 12, 22, 8, 30),
          healthConditions: ['고혈압'],
          compatibilityScore: 0.8,
          mealType: MealType.breakfast,
        ),
        Meal(
          id: 3,
          name: '비빔밥',
          description: '어제 저녁',
          imagePath: '',
          date: DateTime(2026, 12, 21, 19, 0),
          healthConditions: ['고혈압'],
          compatibilityScore: null, // legacy unscored row
          mealType: MealType.dinner,
        ),
        Meal(
          id: 4,
          name: '오래된 식사',
          description: '8일 전',
          imagePath: '',
          date: DateTime(2026, 12, 14, 12, 0),
          healthConditions: ['고혈압'],
          compatibilityScore: 0.2,
          mealType: MealType.lunch,
        ),
      ];

      final summary = WeeklyDietSummary.fromMeals(meals, now: now);

      expect(summary.totalMealsCount, 3);
      expect(summary.todayMealsCount, 2);
      expect(summary.dailyCounts, [0, 0, 0, 0, 0, 1, 2]);
      expect(summary.averageScore, closeTo(0.85, 0.0001));
      expect(summary.mealTypeCounts[MealType.breakfast], 1);
      expect(summary.mealTypeCounts[MealType.lunch], 1);
      expect(summary.mealTypeCounts[MealType.dinner], 1);
      expect(summary.mealTypeCounts[MealType.snack], 0);
      expect(summary.topFoods.first, '비빔밥');
      expect(summary.latestMeal?.id, 1);
    });
  });

  group('FoodRecognitionPrompts recent meals context', () {
    test('formats recent meals and injects them into prompt when non-empty', () {
      final recentMeals = [
        Meal(
          name: '된장찌개',
          description: '설명',
          imagePath: '',
          date: DateTime(2026, 12, 21, 12, 0),
          healthConditions: ['고혈압'],
          compatibilityScore: 0.72,
          mealType: MealType.lunch,
          memo: '국물은 절반만 먹음',
        ),
      ];

      final summary = FoodRecognitionPrompts.formatRecentMealsSummary(recentMeals);
      expect(summary, contains('12/21 점심: 된장찌개 (적합도 72%) - 메모: 국물은 절반만 먹음'));

      final promptWithHistory = FoodRecognitionPrompts.foodAnalysisPrompt(
        '고혈압',
        '반드시 한국어로 응답해주세요.',
        recentMealsSummary: summary,
      );
      expect(promptWithHistory, contains('최근 7일간 사용자의 식사 기록'));
      expect(promptWithHistory, contains('된장찌개'));

      final promptWithoutHistory = FoodRecognitionPrompts.foodAnalysisPrompt(
        '고혈압',
        '반드시 한국어로 응답해주세요.',
      );
      expect(promptWithoutHistory, isNot(contains('최근 7일간 사용자의 식사 기록')));
    });
  });

  group('WeeklyDietSummaryCard widget', () {
    testWidgets('renders full and compact variants with metrics and tap callback', (tester) async {
      final summary = WeeklyDietSummary.fromMeals(
        [
          Meal(
            id: 1,
            name: '연어 샐러드',
            description: '건강함',
            imagePath: '',
            date: DateTime(2026, 12, 22, 12, 0),
            healthConditions: ['당뇨'],
            compatibilityScore: 0.92,
            mealType: MealType.lunch,
          ),
        ],
        now: DateTime(2026, 12, 22, 14, 0),
      );

      bool tapped = false;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(splashFactory: NoSplash.splashFactory),
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  WeeklyDietSummaryCard(
                    summary: summary,
                    compact: true,
                    onTap: () => tapped = true,
                  ),
                  WeeklyDietSummaryCard(
                    summary: summary,
                    compact: false,
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('최근 7일 식단 요약'), findsNWidgets(2));
      expect(find.text('92%'), findsNWidgets(2));
      expect(find.text('점심 1'), findsOneWidget);
      expect(find.text('연어 샐러드'), findsOneWidget);

      await tester.tap(find.text('기록 보기'));
      expect(tapped, isTrue);
    });
  });
}
