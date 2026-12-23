enum HealthConditionGroup {
  popular('인기 목표 · 일상 관리'),
  checkup('건강검진 · 생활 질환'),
  specialized('세부 전문 질환 (암 · 신장 · 임신)');

  final String title;
  const HealthConditionGroup(this.title);
}

class HealthCondition {
  final int id;
  final String name;
  final String description;
  bool isSelected;

  HealthCondition({
    required this.id,
    required this.name,
    required this.description,
    this.isSelected = false,
  });

  HealthConditionGroup get group {
    if (popularConditionIds.contains(id)) {
      return HealthConditionGroup.popular;
    }
    if (specializedConditionIds.contains(id)) {
      return HealthConditionGroup.specialized;
    }
    return HealthConditionGroup.checkup;
  }

  static const List<int> popularConditionIds = [21, 10, 22, 26, 9];
  static const List<int> checkupConditionIds = [2, 3, 18, 1, 20, 17, 16, 23, 4, 5, 19];
  static const List<int> specializedConditionIds = [24, 25, 6, 7, 8, 11, 12, 13, 14, 15];

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'isSelected': isSelected ? 1 : 0,
    };
  }

  factory HealthCondition.fromMap(Map<String, dynamic> map) {
    return HealthCondition(
      id: map['id'],
      name: map['name'],
      description: map['description'],
      isSelected: map['isSelected'] == 1,
    );
  }

  HealthCondition copyWith({
    int? id,
    String? name,
    String? description,
    bool? isSelected,
  }) {
    return HealthCondition(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      isSelected: isSelected ?? this.isSelected,
    );
  }
}

/// Popular quick-add suggestions for custom user-entered conditions/allergies.
const List<String> suggestedCustomConditions = [
  '갑각류 알레르기',
  '견과류 알레르기',
  '유당불내증',
  '글루텐 민감',
  '저염식',
  '카페인 제한',
  '야식 줄이기',
];

// 기본 건강 상태 리스트 (기존 SQLite ID 1~20 호환 유지 + 신규 일상/건강검진 항목 21~26 추가)
List<HealthCondition> defaultHealthConditions = [
  // 인기 목표 · 일상 관리
  HealthCondition(
    id: 21,
    name: '혈당 스파이크 관리',
    description: '식후 혈당 급상승을 줄이는 저당·저GI 식단 관리',
  ),
  HealthCondition(
    id: 10,
    name: '살빼기',
    description: '체중 감량을 위한 저칼로리·포만감 중심 식단',
  ),
  HealthCondition(
    id: 22,
    name: '저속노화 식단',
    description: '정제 탄수화물·당류를 줄이고 통곡물·채소 중심 식단',
  ),
  HealthCondition(
    id: 26,
    name: '고단백 · 클린 식단',
    description: '근손실 방지와 균형 잡힌 단백질 섭취 중심 식단',
  ),
  HealthCondition(
    id: 9,
    name: '근육질 몸만들기',
    description: '근육량 증가를 위한 고단백 식단 필요',
  ),

  // 건강검진 · 생활 질환
  HealthCondition(
    id: 2,
    name: '당뇨',
    description: '혈당 지수가 높은 음식 제한이 필요함',
  ),
  HealthCondition(
    id: 3,
    name: '고혈압',
    description: '나트륨이 높은 음식 제한이 필요함',
  ),
  HealthCondition(
    id: 18,
    name: '고지혈증',
    description: '혈중 지방(콜레스테롤, 중성지방) 수치 관리 필요',
  ),
  HealthCondition(
    id: 1,
    name: '콜레스테롤',
    description: '콜레스테롤이 높은 음식 제한이 필요함',
  ),
  HealthCondition(
    id: 20,
    name: '지방간',
    description: '간 건강 개선을 위한 저당·저지방 식단 관리 필요',
  ),
  HealthCondition(
    id: 17,
    name: '대사증후군',
    description: '복부 비만, 고혈압, 고혈당, 고지혈증 등 복합적인 관리 필요',
  ),
  HealthCondition(
    id: 16,
    name: '통풍',
    description: '퓨린 함량이 높은 음식 제한이 필요함',
  ),
  HealthCondition(
    id: 23,
    name: '역류성 식도염',
    description: '카페인·매운 음식·기름진 음식 등 위산 자극 제한',
  ),
  HealthCondition(
    id: 4,
    name: '위장 질환',
    description: '자극적인 음식 제한이 필요함',
  ),
  HealthCondition(
    id: 5,
    name: '알레르기',
    description: '특정 음식에 알레르기가 있음',
  ),
  HealthCondition(
    id: 19,
    name: '비만',
    description: '체중 관리 및 건강한 식습관 필요',
  ),

  // 세부 전문 질환 (기본 접힘 영역)
  HealthCondition(
    id: 24,
    name: '신장 질환',
    description: '나트륨·칼륨·인 섭취량 조절이 필요한 식단',
  ),
  HealthCondition(
    id: 25,
    name: '임신성 당뇨 · 임산부',
    description: '산모와 태아를 위한 안전한 저당·균형 식단',
  ),
  HealthCondition(
    id: 6,
    name: '유방암',
    description: '유방암 환자를 위한 식단 필요',
  ),
  HealthCondition(
    id: 7,
    name: '대장암',
    description: '대장암 환자를 위한 식단 필요',
  ),
  HealthCondition(
    id: 8,
    name: '폐암',
    description: '폐암 환자를 위한 식단 필요',
  ),
  HealthCondition(
    id: 11,
    name: '위암',
    description: '위암 환자를 위한 식단 필요',
  ),
  HealthCondition(
    id: 12,
    name: '간암',
    description: '간암 환자를 위한 식단 필요',
  ),
  HealthCondition(
    id: 13,
    name: '췌장암',
    description: '췌장암 환자를 위한 식단 필요',
  ),
  HealthCondition(
    id: 14,
    name: '갑상선암',
    description: '갑상선암 환자를 위한 식단 필요',
  ),
  HealthCondition(
    id: 15,
    name: '전립선암',
    description: '전립선암 환자를 위한 식단 필요',
  ),
];