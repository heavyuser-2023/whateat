import 'package:shared_preferences/shared_preferences.dart';
import '../database/database_helper.dart';
import '../models/health_condition.dart';
import '../utils/logger.dart';

class HealthProfile {
  final List<HealthCondition> allConditions;
  final List<String> customConditions;
  final bool hasCompletedSetup;

  const HealthProfile({
    required this.allConditions,
    required this.customConditions,
    required this.hasCompletedSetup,
  });

  List<HealthCondition> get selectedConditions =>
      allConditions.where((c) => c.isSelected).toList();

  /// Combined list of preset condition names + custom user-entered tags.
  List<String> get activeConditionNames {
    final seen = <String>{};
    final result = <String>[];
    for (final condition in selectedConditions) {
      if (seen.add(condition.name)) {
        result.add(condition.name);
      }
    }
    for (final custom in customConditions) {
      final trimmed = custom.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        result.add(trimmed);
      }
    }
    return result;
  }

  int get totalSelectedCount => activeConditionNames.length;
  bool get hasAnyCondition => activeConditionNames.isNotEmpty;
}

/// Manages persistent user health goals, preset conditions, and custom tags.
class HealthProfileService {
  static const String selectedIdsKey = 'selectedHealthConditions';
  static const String customConditionsKey = 'customHealthConditions';
  static const String setupCompletedKey = 'healthProfileSetupCompleted';
  static const int maxCustomConditions = 10;

  /// Normalizes and validates a custom condition label before adding it.
  static List<String> addCustomCondition(
    List<String> existing,
    String rawInput,
  ) {
    final normalized = rawInput.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalized.isEmpty) return List<String>.from(existing);
    if (existing.length >= maxCustomConditions) {
      return List<String>.from(existing);
    }
    final alreadyExists = existing.any(
      (item) => item.trim().toLowerCase() == normalized.toLowerCase(),
    );
    if (alreadyExists) return List<String>.from(existing);
    return [...existing, normalized];
  }

  static List<String> removeCustomCondition(
    List<String> existing,
    String target,
  ) {
    return existing.where((item) => item != target).toList();
  }

  static Future<HealthProfile> loadProfile() async {
    final prefs = await SharedPreferences.getInstance();
    final savedIds = prefs.getStringList(selectedIdsKey) ?? const <String>[];
    final customTags =
        prefs.getStringList(customConditionsKey) ?? const <String>[];
    final explicitlyCompleted = prefs.getBool(setupCompletedKey) ?? false;

    List<HealthCondition> dbConditions;
    try {
      dbConditions = await DatabaseHelper.instance.getHealthConditions();
    } catch (e) {
      AppLogger.warning('HealthProfileService: DB 로드 실패, 기본 목록 사용: $e');
      dbConditions = defaultHealthConditions
          .map((c) => c.copyWith(isSelected: false))
          .toList();
    }

    // Ensure every preset from defaultHealthConditions exists in display order
    final byId = <int, HealthCondition>{
      for (final c in dbConditions) c.id: c,
    };
    final ordered = <HealthCondition>[];
    final savedIdSet = savedIds.toSet();

    for (final preset in defaultHealthConditions) {
      final dbItem = byId[preset.id];
      final isSelected = savedIdSet.contains(preset.id.toString()) ||
          (savedIds.isEmpty && (dbItem?.isSelected ?? false));
      ordered.add(
        preset.copyWith(isSelected: isSelected),
      );
    }

    final hasSetup =
        explicitlyCompleted || savedIds.isNotEmpty || customTags.isNotEmpty;

    return HealthProfile(
      allConditions: ordered,
      customConditions: List<String>.from(customTags),
      hasCompletedSetup: hasSetup,
    );
  }

  static Future<void> saveProfile({
    required List<HealthCondition> conditions,
    required List<String> customConditions,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    final selectedIds = conditions
        .where((c) => c.isSelected)
        .map((c) => c.id.toString())
        .toList();

    final cleanedCustom = <String>[];
    for (final tag in customConditions) {
      final trimmed = tag.trim();
      if (trimmed.isNotEmpty &&
          !cleanedCustom.any((t) => t.toLowerCase() == trimmed.toLowerCase())) {
        cleanedCustom.add(trimmed);
      }
    }

    await prefs.setStringList(selectedIdsKey, selectedIds);
    await prefs.setStringList(customConditionsKey, cleanedCustom);
    await prefs.setBool(setupCompletedKey, true);

    try {
      for (final condition in conditions) {
        await DatabaseHelper.instance.updateHealthCondition(condition);
      }
    } catch (e) {
      AppLogger.warning('HealthProfileService: SQLite 동기화 건너뜀: $e');
    }

    AppLogger.info(
      '건강 프로필 저장 완료: 프리셋 ${selectedIds.length}개, 직접 입력 ${cleanedCustom.length}개',
    );
  }
}
