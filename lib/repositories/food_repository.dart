import 'dart:io';
import '../database/database_helper.dart';
import '../models/diet_summary.dart';
import '../models/food_analysis_result.dart';
import '../models/meal.dart';
import '../services/food_recognition_service.dart';
import '../utils/logger.dart';

class FoodRepository {
  final FoodRecognitionService _recognitionService = FoodRecognitionService();
  final DatabaseHelper _databaseHelper = DatabaseHelper.instance;

  Future<FoodAnalysisResult> analyzeFood(
    File imageFile,
    List<String> healthConditions, {
    bool includeRecentHistory = true,
  }) async {
    AppLogger.info('Repository: Analyzing food image');
    List<Meal> recentMeals = const [];
    if (includeRecentHistory) {
      try {
        recentMeals = await _databaseHelper.getRecentMeals(days: 7, limit: 10);
        AppLogger.info('Repository: Loaded ${recentMeals.length} recent meals for AI context');
      } catch (e) {
        AppLogger.warning('Repository: Failed to load recent meals for AI context: $e');
      }
    }

    return await _recognitionService.analyzeFoodImage(
      imageFile,
      healthConditions,
      recentMeals: recentMeals,
    );
  }

  Future<int> saveMeal(Meal meal) async {
    AppLogger.info('Repository: Saving meal ${meal.name}');
    return await _databaseHelper.insertMeal(meal);
  }

  Future<int> updateMeal(Meal meal) async {
    AppLogger.info('Repository: Updating meal ID ${meal.id}');
    return await _databaseHelper.updateMeal(meal);
  }

  Future<List<Meal>> getMealHistory() async {
    AppLogger.info('Repository: Fetching meal history');
    return await _databaseHelper.getMeals();
  }

  Future<List<Meal>> getRecentMeals({int days = 7, int limit = 15}) async {
    AppLogger.info('Repository: Fetching recent meals ($days days)');
    return await _databaseHelper.getRecentMeals(days: days, limit: limit);
  }

  Future<WeeklyDietSummary> getWeeklyDietSummary() async {
    final recentMeals = await _databaseHelper.getRecentMeals(days: 7, limit: 100);
    return WeeklyDietSummary.fromMeals(recentMeals);
  }

  Future<void> deleteMeal(int id) async {
    AppLogger.info('Repository: Deleting meal ID $id');
    await _databaseHelper.deleteMeal(id);
  }
}
