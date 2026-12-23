enum AnalysisPhotoType {
  meal('meal', '한 끼 밥상', '음식별 적합도 분석'),
  menu('menu', '메뉴판 · 배달앱', '이 메뉴판에서 추천하는 메뉴 순위'),
  nutritionLabel('nutrition_label', '영양성분표 · 원재료', '제품 분석 및 대체 추천'),
  unknown('unknown', '음식 분석', '맞춤 분석 결과');

  final String storageKey;
  final String badgeLabel;
  final String recommendationsHeading;

  const AnalysisPhotoType(
    this.storageKey,
    this.badgeLabel,
    this.recommendationsHeading,
  );

  static AnalysisPhotoType fromStorage(String? value) {
    final normalized = value?.trim().toLowerCase() ?? '';
    for (final type in AnalysisPhotoType.values) {
      if (type.storageKey == normalized) {
        return type;
      }
    }
    return AnalysisPhotoType.meal;
  }
}

enum TrafficLightStatus {
  green('green', '안심 · 추천', '지금 먹어도 좋아요'),
  yellow('yellow', '조절 필요', '섭취 방법만 조금 조절해보세요'),
  red('red', '주의 · 피하기', '섭취를 줄이거나 대체 메뉴를 권장해요');

  final String storageKey;
  final String label;
  final String defaultSubtitle;

  const TrafficLightStatus(
    this.storageKey,
    this.label,
    this.defaultSubtitle,
  );

  static TrafficLightStatus fromScore(double score) {
    if (score >= 0.75) return TrafficLightStatus.green;
    if (score >= 0.45) return TrafficLightStatus.yellow;
    return TrafficLightStatus.red;
  }

  static TrafficLightStatus fromStorage(
    String? value, {
    double? fallbackScore,
  }) {
    final normalized = value?.trim().toLowerCase() ?? '';
    for (final status in TrafficLightStatus.values) {
      if (status.storageKey == normalized) {
        return status;
      }
    }
    if (fallbackScore != null) {
      return fromScore(fallbackScore);
    }
    return TrafficLightStatus.yellow;
  }
}

class FoodAnalysisResult {
  final String recognizedFood;
  final String evaluation;
  final List<FoodRecommendation> recommendations;
  final AnalysisPhotoType photoType;
  final TrafficLightStatus trafficLight;
  final String headline;
  final List<String> eatingTips;
  final List<String> cautionPoints;
  final List<String> avoidFoods;

  FoodAnalysisResult({
    required this.recognizedFood,
    required this.evaluation,
    required this.recommendations,
    this.photoType = AnalysisPhotoType.meal,
    TrafficLightStatus? trafficLight,
    this.headline = '',
    this.eatingTips = const [],
    this.cautionPoints = const [],
    this.avoidFoods = const [],
  }) : trafficLight = trafficLight ??
            (recommendations.isNotEmpty
                ? TrafficLightStatus.fromScore(
                    recommendations
                        .map((r) => r.compatibilityScore)
                        .reduce((a, b) => a > b ? a : b),
                  )
                : TrafficLightStatus.yellow);

  double? get primaryScore {
    if (recommendations.isEmpty) return null;
    final top = recommendations
        .map((r) => r.compatibilityScore)
        .reduce((a, b) => a > b ? a : b);
    return top.clamp(0.0, 1.0);
  }
}

class FoodRecommendation {
  final String name;
  final String description;
  final double compatibilityScore;
  final String source;

  FoodRecommendation({
    required this.name,
    required this.description,
    required this.compatibilityScore,
    this.source = '',
  });

  TrafficLightStatus get trafficLight =>
      TrafficLightStatus.fromScore(compatibilityScore);

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'description': description,
      'compatibilityScore': compatibilityScore,
      'source': source,
    };
  }

  factory FoodRecommendation.fromMap(Map<String, dynamic> map) {
    String name = '';
    if (map['name'] != null) {
      name = map['name'] is List
          ? (map['name'] as List).join(', ')
          : map['name'].toString();
    }

    String description = '';
    if (map['description'] != null) {
      description = map['description'] is List
          ? (map['description'] as List).join(' ')
          : map['description'].toString();
    }

    String source = '';
    if (map['source'] != null) {
      source = map['source'] is List
          ? (map['source'] as List).join(', ')
          : map['source'].toString();
    }

    double score = 0.0;
    final rawScore = map['compatibilityScore'];
    if (rawScore is num) {
      score = rawScore.toDouble().clamp(0.0, 1.0);
    } else if (rawScore != null) {
      score = (double.tryParse(rawScore.toString()) ?? 0.0).clamp(0.0, 1.0);
    }

    return FoodRecommendation(
      name: name,
      description: description,
      compatibilityScore: score,
      source: source,
    );
  }
}
