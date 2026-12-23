import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:what_eat/models/food_analysis_result.dart';
import 'package:what_eat/models/health_condition.dart';
import 'package:what_eat/services/diet_pdf_service.dart';
import 'package:what_eat/services/health_profile_service.dart';
import 'package:what_eat/services/prompt_config.dart';

void main() {
  group('HealthCondition grouping & HealthProfileService custom tags', () {
    test('categorizes everyday popular goals, checkup conditions, and specialized diseases cleanly', () {
      final ids = defaultHealthConditions.map((c) => c.id).toSet();
      // Preserve all legacy IDs 1..20 + new IDs 21..26
      for (int id = 1; id <= 26; id++) {
        expect(ids.contains(id), isTrue, reason: 'Missing condition id $id');
      }

      final bloodSugar = defaultHealthConditions.firstWhere((c) => c.id == 21);
      final diabetes = defaultHealthConditions.firstWhere((c) => c.id == 2);
      final kidney = defaultHealthConditions.firstWhere((c) => c.id == 24);
      final breastCancer = defaultHealthConditions.firstWhere((c) => c.id == 6);

      expect(bloodSugar.group, HealthConditionGroup.popular);
      expect(diabetes.group, HealthConditionGroup.checkup);
      expect(kidney.group, HealthConditionGroup.specialized);
      expect(breastCancer.group, HealthConditionGroup.specialized);
    });

    test('adds, deduplicates, trims, caps, and removes custom conditions cleanly', () {
      var list = <String>[];
      list = HealthProfileService.addCustomCondition(list, '  갑각류   알레르기  ');
      list = HealthProfileService.addCustomCondition(list, '갑각류 알레르기');
      list = HealthProfileService.addCustomCondition(list, '');
      list = HealthProfileService.addCustomCondition(list, '와파린 복용');

      expect(list, ['갑각류 알레르기', '와파린 복용']);

      list = HealthProfileService.removeCustomCondition(list, '갑각류 알레르기');
      expect(list, ['와파린 복용']);

      // Enforce maxCustomConditions cap
      var capped = <String>[];
      for (int i = 0; i < 15; i++) {
        capped = HealthProfileService.addCustomCondition(capped, '조건 $i');
      }
      expect(capped.length, HealthProfileService.maxCustomConditions);
    });

    test('HealthProfile merges selected preset names and custom tags without duplicates', () {
      final profile = HealthProfile(
        allConditions: [
          defaultHealthConditions.firstWhere((c) => c.id == 21).copyWith(isSelected: true),
          defaultHealthConditions.firstWhere((c) => c.id == 10).copyWith(isSelected: false),
          defaultHealthConditions.firstWhere((c) => c.id == 2).copyWith(isSelected: true),
        ],
        customConditions: const ['당뇨', '갑각류 알레르기'],
        hasCompletedSetup: true,
      );

      expect(profile.activeConditionNames, ['혈당 스파이크 관리', '당뇨', '갑각류 알레르기']);
      expect(profile.totalSelectedCount, 3);
      expect(profile.hasAnyCondition, isTrue);
    });
  });

  group('3-mode photo detection & TrafficLightStatus', () {
    test('maps photo_type and traffic_light storage values and score fallbacks', () {
      expect(AnalysisPhotoType.fromStorage('menu'), AnalysisPhotoType.menu);
      expect(
        AnalysisPhotoType.fromStorage('nutrition_label'),
        AnalysisPhotoType.nutritionLabel,
      );
      expect(AnalysisPhotoType.fromStorage('meal'), AnalysisPhotoType.meal);
      expect(AnalysisPhotoType.fromStorage('invalid'), AnalysisPhotoType.meal);

      expect(TrafficLightStatus.fromScore(0.85), TrafficLightStatus.green);
      expect(TrafficLightStatus.fromScore(0.60), TrafficLightStatus.yellow);
      expect(TrafficLightStatus.fromScore(0.30), TrafficLightStatus.red);
      expect(
        TrafficLightStatus.fromStorage(null, fallbackScore: 0.2),
        TrafficLightStatus.red,
      );
    });

    test('prompt includes 3-mode auto-detection and actionable eating tips instructions', () {
      final prompt = FoodRecognitionPrompts.foodAnalysisPrompt(
        '혈당 스파이크 관리, 저염식',
        '반드시 한국어로 응답해주세요.',
      );

      expect(prompt, contains('meal'));
      expect(prompt, contains('menu'));
      expect(prompt, contains('nutrition_label'));
      expect(prompt, contains('traffic_light'));
      expect(prompt, contains('eating_tips'));
      expect(prompt, contains('혈당 스파이크 관리, 저염식'));
    });

    test('generates valid Korean PDF with nutrition_label red traffic light and eating tips', () async {
      final regularBytes =
          File(DietPdfService.regularFontAssetPath).readAsBytesSync();
      final boldBytes =
          File(DietPdfService.boldFontAssetPath).readAsBytesSync();

      final analysis = FoodAnalysisResult(
        photoType: AnalysisPhotoType.nutritionLabel,
        trafficLight: TrafficLightStatus.red,
        headline: '당류와 나트륨 함량이 높아 간식 대체를 권장해요',
        recognizedFood: '초코 크림 웨이퍼 (영양성분표)',
        evaluation: '1회 제공량 기준 당류 24g, 포화지방 9g으로 혈당 스파이크 위험이 높습니다.',
        eatingTips: const [
          '드셔야 한다면 한 번에 1/3 봉지만 나눠 드세요',
          '무가당 그릭요거트나 견과류와 함께 드시면 혈당 상승이 완만해져요',
        ],
        cautionPoints: const ['당류 높음', '포화지방 주의', '혈당 스파이크'],
        avoidFoods: const ['액상과당', '팜유(경화유)'],
        recommendations: [
          FoodRecommendation(
            name: '초코 크림 웨이퍼',
            description: '당류 비중이 높아 공복 섭취 시 혈당이 급격히 상승합니다.',
            compatibilityScore: 0.25,
            source: '출처 정보 없음',
          ),
          FoodRecommendation(
            name: '무가당 아몬드 · 다크초콜릿 70% 소량',
            description: '당류가 낮고 식이섬유와 불포화지방이 풍부한 대체 간식입니다.',
            compatibilityScore: 0.86,
            source: '출처 정보 없음',
          ),
        ],
      );

      final Uint8List pdfBytes = await DietPdfService.generateAnalysisResultPdf(
        analysisResult: analysis,
        healthConditions: const ['혈당 스파이크 관리', '살빼기'],
        regularFontBytes: regularBytes,
        boldFontBytes: boldBytes,
      );

      expect(pdfBytes.length, greaterThan(1000));
      expect(ascii.decode(pdfBytes.sublist(0, 5)), '%PDF-');
    });
  });
}
