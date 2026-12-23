import 'package:intl/intl.dart';
import '../models/meal.dart';

class FoodRecognitionPrompts {
  static String formatRecentMealsSummary(List<Meal> recentMeals, {int maxItems = 10}) {
    if (recentMeals.isEmpty) return '';

    final dateFormat = DateFormat('MM/dd');
    final lines = recentMeals.take(maxItems).map((meal) {
      final dateStr = dateFormat.format(meal.date);
      final scorePart = meal.compatibilityScore != null
          ? ' (적합도 ${(meal.compatibilityScore! * 100).round()}%)'
          : '';
      final trimmedMemo = meal.memo.trim();
      final memoPart = trimmedMemo.isNotEmpty
          ? ' - 메모: ${trimmedMemo.length > 40 ? '${trimmedMemo.substring(0, 40)}...' : trimmedMemo}'
          : '';
      return '- $dateStr ${meal.mealType.label}: ${meal.name}$scorePart$memoPart';
    }).join('\n');

    return lines;
  }

  static String foodAnalysisPrompt(
    String healthConditionsText,
    String langInstruction, {
    String? recentMealsSummary,
  }) {
    final hasHistory =
        recentMealsSummary != null && recentMealsSummary.trim().isNotEmpty;
    final historySection = hasHistory
        ? '''

최근 7일간 사용자의 식사 기록:
$recentMealsSummary

최근 식사 기록도 함께 고려하여 영양 균형이나 반복되는 식습관(예: 나트륨·당류·정제 탄수화물 편중, 단백질·채소 부족 등)을 보완할 수 있도록 평가(evaluation), 섭취 꿀팁(eating_tips), 추천(recommendations)에 반영해주세요.
'''
        : '';

    return '''
당신은 사용자의 식사 전 3초 의사결정을 돕는 과학 기반 AI 식단 신호등 코치입니다.
첨부된 이미지를 분석하고 다음 건강 목표/상태에 맞는지 평가해주세요: $healthConditionsText.$historySection

먼저 이미지가 다음 3가지 유형 중 무엇인지 자동 판별하여 `photo_type`에 정확히 지정하세요:
- `meal`: 실제 차려진 음식, 한 끼 밥상, 도시락, 음료/간식 실물 사진
- `menu`: 식당 메뉴판, 키오스크 화면, 배달앱 메뉴 목록 캡처
- `nutrition_label`: 가공식품·편의점·마트 제품의 영양성분표, 원재료명, 식품 패키지

지정된 JSON 응답 스키마에 맞춰 다음 내용을 작성해주세요:
1. `photo_type`: 'meal' | 'menu' | 'nutrition_label' 중 하나
2. `traffic_light`: 사용자의 건강 목표/상태 기준 전체 신호등 판정
   - `green`: 안심하고 먹기 좋음 (적합도 75% 이상 수준)
   - `yellow`: 먹을 수 있으나 양·조리법·섭취 순서 조절 필요 (적합도 45~74% 수준)
   - `red`: 현재 건강 목표/상태에 부담이 커서 피하거나 대체 권장 (적합도 45% 미만 수준)
3. `headline`: 3초 만에 이해할 수 있는 한 줄 핵심 판정 (35자 이내, 직관적이고 친근하게)
4. `recognized_food`: 인식된 핵심 음식, 메뉴판 종류 또는 제품명
5. `evaluation`: 객관적이고 과학적인 근거에 기반한 핵심 요약 평가 (2~3문장)
6. `eating_tips`: 무조건 "먹지 마세요" 대신, 당장 실천할 수 있는 현실적인 섭취 꿀팁 2~3개 (예: "채소 반찬을 먼저 먹고 밥을 드세요", "국물은 절반 이하로 남기면 나트륨을 크게 줄일 수 있어요", "식후 15분 가볍게 걸어 혈당 스파이크를 완화하세요")
7. `caution_points`: 주의해야 할 핵심 영양소/성분 짧은 태그 0~4개 (예: "나트륨 주의", "당류 높음", "혈당 스파이크", "포화지방 주의")
8. `avoid_foods`:
   - `menu`일 때: 메뉴판에서 피하는 것이 좋은 메뉴 이름들 (0~3개)
   - `nutrition_label`일 때: 주의해야 할 원재료/첨가물 또는 과다 영양소 (0~3개)
   - `meal`일 때: 빼거나 줄이면 좋은 구성 요소(예: "찌개 국물", "튀김옷", "달콤한 소스") (0~3개)
9. `recommendations`: 유형에 맞춰 구성
   - `menu`: 메뉴판에 보이는 주 요리 중 건강 목표에 가장 적합한 음식 순위 (1~5개, 반찬/음료 제외)
   - `meal`: 사진 속 메인 음식(들) 각각의 적합도 평가 (1~3개)
   - `nutrition_label`: 해당 제품 자체의 평가 1개 + 더 건강한 대체 식품/간식 제안 1~2개
   - 각 항목의 `source`는 학술 자료·공신력 있는 기관 공식 URL만 사용하고, 없다면 '출처 정보 없음'으로 표시하세요. 개인 블로그나 일반 웹사이트는 절대 포함하지 마세요.

**매우 중요:** 모든 평가는 객관적이고 과학적인 영양 근거에 기반해야 하며 근거 없는 과장은 피하세요.

$langInstruction
''';
  }
}
