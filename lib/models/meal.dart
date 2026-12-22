import 'dart:convert';
import '../utils/logger.dart';

enum MealType {
  breakfast('breakfast', '아침'),
  lunch('lunch', '점심'),
  dinner('dinner', '저녁'),
  snack('snack', '간식');

  final String storageKey;
  final String label;

  const MealType(this.storageKey, this.label);

  static MealType fromStorage(String? value, {DateTime? fallbackDate}) {
    if (value != null && value.isNotEmpty) {
      for (final type in MealType.values) {
        if (type.storageKey == value || type.label == value) {
          return type;
        }
      }
    }
    return inferFromDateTime(fallbackDate ?? DateTime.now());
  }

  static MealType inferFromDateTime(DateTime dateTime) {
    final hour = dateTime.hour;
    if (hour >= 5 && hour < 11) return MealType.breakfast;
    if (hour >= 11 && hour < 16) return MealType.lunch;
    if (hour >= 16 && hour < 22) return MealType.dinner;
    return MealType.snack;
  }
}

class Meal {
  final int? id;
  final String name;
  final String description;
  final String imagePath;
  final List<int>? imageData;
  final DateTime date;
  final List<String> healthConditions;
  final double? compatibilityScore;
  final MealType mealType;
  final String memo;

  Meal({
    this.id,
    required this.name,
    required this.description,
    required this.imagePath,
    this.imageData,
    required this.date,
    required this.healthConditions,
    this.compatibilityScore,
    MealType? mealType,
    this.memo = '',
  }) : mealType = mealType ?? MealType.inferFromDateTime(date);

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'imagePath': imagePath,
      'imageData': imageData,
      'date': date.toIso8601String(),
      'healthConditions': jsonEncode(healthConditions),
      'compatibilityScore': compatibilityScore,
      'mealType': mealType.storageKey,
      'memo': memo,
    };
  }

  factory Meal.fromMap(Map<String, dynamic> map) {
    try {
      int? id;
      if (map['id'] != null) {
        id = map['id'] is int ? map['id'] : int.tryParse(map['id'].toString());
      }

      DateTime date;
      try {
        date = DateTime.parse(map['date']);
      } catch (e) {
        AppLogger.warning('날짜 파싱 오류: ${map['date']}');
        date = DateTime.now();
      }

      final String imagePath = map['imagePath']?.toString() ?? '';

      List<int>? imageData;
      if (map['imageData'] != null) {
        imageData = List<int>.from(map['imageData']);
      }

      List<String> healthConditions = [];
      try {
        if (map['healthConditions'] != null) {
          final decodedConditions = map['healthConditions'] is String
              ? jsonDecode(map['healthConditions'])
              : map['healthConditions'];
          if (decodedConditions is List) {
            healthConditions = List<String>.from(decodedConditions);
          }
        }
      } catch (e) {
        AppLogger.warning('건강 조건 파싱 오류: ${map['healthConditions']}');
      }

      double? compatibilityScore;
      if (map['compatibilityScore'] != null) {
        final rawScore = map['compatibilityScore'];
        if (rawScore is num) {
          compatibilityScore = rawScore.toDouble().clamp(0.0, 1.0);
        } else {
          final parsed = double.tryParse(rawScore.toString());
          if (parsed != null) {
            compatibilityScore = parsed.clamp(0.0, 1.0);
          }
        }
      }

      final mealType = MealType.fromStorage(
        map['mealType']?.toString(),
        fallbackDate: date,
      );

      final String memo = map['memo']?.toString() ?? '';

      return Meal(
        id: id,
        name: map['name']?.toString() ?? '알 수 없는 식사',
        description: map['description']?.toString() ?? '',
        imagePath: imagePath,
        imageData: imageData,
        date: date,
        healthConditions: healthConditions,
        compatibilityScore: compatibilityScore,
        mealType: mealType,
        memo: memo,
      );
    } catch (e) {
      AppLogger.error('Meal 객체 생성 중 오류', e);
      return Meal(
        id: null,
        name: '데이터 오류',
        description: '식사 정보를 불러오는 중 오류가 발생했습니다.',
        imagePath: '',
        imageData: null,
        date: DateTime.now(),
        healthConditions: [],
      );
    }
  }

  Meal copyWith({
    int? id,
    String? name,
    String? description,
    String? imagePath,
    List<int>? imageData,
    DateTime? date,
    List<String>? healthConditions,
    double? compatibilityScore,
    MealType? mealType,
    String? memo,
  }) {
    return Meal(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      imagePath: imagePath ?? this.imagePath,
      imageData: imageData ?? this.imageData,
      date: date ?? this.date,
      healthConditions: healthConditions ?? this.healthConditions,
      compatibilityScore: compatibilityScore ?? this.compatibilityScore,
      mealType: mealType ?? this.mealType,
      memo: memo ?? this.memo,
    );
  }
}