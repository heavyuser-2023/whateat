import 'meal.dart';

class WeeklyDietSummary {
  final int totalMealsCount;
  final int todayMealsCount;
  final double? averageScore;
  final Map<MealType, int> mealTypeCounts;
  final List<DateTime> days;
  final List<int> dailyCounts;
  final List<String> topFoods;
  final Meal? latestMeal;

  const WeeklyDietSummary({
    required this.totalMealsCount,
    required this.todayMealsCount,
    required this.averageScore,
    required this.mealTypeCounts,
    required this.days,
    required this.dailyCounts,
    required this.topFoods,
    required this.latestMeal,
  });

  factory WeeklyDietSummary.fromMeals(List<Meal> meals, {DateTime? now}) {
    final reference = now ?? DateTime.now();
    final todayStart = DateTime(reference.year, reference.month, reference.day);
    final windowStart = todayStart.subtract(const Duration(days: 6));
    final windowEndExclusive = todayStart.add(const Duration(days: 1));

    final days = List<DateTime>.generate(
      7,
      (index) => windowStart.add(Duration(days: index)),
    );
    final dailyCounts = List<int>.filled(7, 0);
    final mealTypeCounts = <MealType, int>{
      for (final type in MealType.values) type: 0,
    };

    final weeklyMeals = <Meal>[];
    final foodFrequency = <String, int>{};
    double scoreSum = 0.0;
    int scoredCount = 0;

    for (final meal in meals) {
      if (!meal.date.isBefore(windowStart) && meal.date.isBefore(windowEndExclusive)) {
        weeklyMeals.add(meal);

        final mealDay = DateTime(meal.date.year, meal.date.month, meal.date.day);
        final dayIndex = mealDay.difference(windowStart).inDays;
        if (dayIndex >= 0 && dayIndex < 7) {
          dailyCounts[dayIndex]++;
        }

        mealTypeCounts[meal.mealType] = (mealTypeCounts[meal.mealType] ?? 0) + 1;

        if (meal.compatibilityScore != null) {
          scoreSum += meal.compatibilityScore!;
          scoredCount++;
        }

        for (final rawName in meal.name.split(',')) {
          final foodName = rawName.trim();
          if (foodName.isNotEmpty) {
            foodFrequency[foodName] = (foodFrequency[foodName] ?? 0) + 1;
          }
        }
      }
    }

    weeklyMeals.sort((a, b) => b.date.compareTo(a.date));

    final sortedFoods = foodFrequency.entries.toList()
      ..sort((a, b) {
        final countCompare = b.value.compareTo(a.value);
        return countCompare != 0 ? countCompare : a.key.compareTo(b.key);
      });

    return WeeklyDietSummary(
      totalMealsCount: weeklyMeals.length,
      todayMealsCount: dailyCounts[6],
      averageScore: scoredCount > 0 ? scoreSum / scoredCount : null,
      mealTypeCounts: mealTypeCounts,
      days: days,
      dailyCounts: dailyCounts,
      topFoods: sortedFoods.take(3).map((e) => e.key).toList(),
      latestMeal: weeklyMeals.isNotEmpty ? weeklyMeals.first : null,
    );
  }
}
