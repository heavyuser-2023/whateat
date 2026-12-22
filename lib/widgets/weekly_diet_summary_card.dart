import 'package:flutter/material.dart';
import '../models/diet_summary.dart';
import '../models/meal.dart';
import '../theme/app_theme.dart';

class WeeklyDietSummaryCard extends StatelessWidget {
  final WeeklyDietSummary summary;
  final bool compact;
  final VoidCallback? onTap;

  const WeeklyDietSummaryCard({
    super.key,
    required this.summary,
    this.compact = false,
    this.onTap,
  });

  static const List<String> _koreanWeekdays = ['월', '화', '수', '목', '금', '토', '일'];

  Color _scoreColor(double score) {
    if (score >= 0.8) return AppColors.secondary;
    if (score >= 0.6) return const Color(0xFFF59E0B);
    return AppColors.error;
  }

  @override
  Widget build(BuildContext context) {
    final scoreText = summary.averageScore != null
        ? '${(summary.averageScore! * 100).round()}%'
        : '-';
    final scoreColor = summary.averageScore != null
        ? _scoreColor(summary.averageScore!)
        : AppColors.textBody;

    final cardContent = Container(
      padding: EdgeInsets.all(compact ? 18 : 20),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: compact ? 0.88 : 0.96),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.9), width: 1),
        boxShadow: [
          BoxShadow(
            color: AppColors.secondary.withValues(alpha: 0.08),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: AppColors.chipBackground,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(
                  Icons.insights_rounded,
                  color: AppColors.secondary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '최근 7일 식단 요약',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                    ),
                    Text(
                      summary.totalMealsCount > 0
                          ? '꾸준한 기록이 AI 추천 정확도를 높여줘요'
                          : '첫 식사를 기록하면 주간 리포트가 채워져요',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: AppColors.textBody,
                            fontSize: 12,
                          ),
                    ),
                  ],
                ),
              ),
              if (onTap != null)
                const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '기록 보기',
                      style: TextStyle(
                        color: AppColors.secondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    SizedBox(width: 2),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: AppColors.secondary,
                      size: 18,
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _buildMetricTile(
                  label: '오늘 기록',
                  value: '${summary.todayMealsCount}끼',
                  valueColor: AppColors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildMetricTile(
                  label: '7일 합계',
                  value: '${summary.totalMealsCount}끼',
                  valueColor: AppColors.textPrimary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _buildMetricTile(
                  label: '평균 적합도',
                  value: scoreText,
                  valueColor: scoreColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildWeeklyBarChart(),
          if (!compact) ...[
            const SizedBox(height: 16),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: MealType.values.map((type) {
                final count = summary.mealTypeCounts[type] ?? 0;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: count > 0
                        ? AppColors.chipBackground
                        : const Color(0xFFF3F4F6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${type.label} $count',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: count > 0 ? AppColors.secondary : Colors.grey.shade500,
                    ),
                  ),
                );
              }).toList(),
            ),
            if (summary.topFoods.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '자주 기록한 메뉴: ',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textBody,
                    ),
                  ),
                  Expanded(
                    child: Text(
                      summary.topFoods.join(', '),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ],
      ),
    );

    if (onTap == null) {
      return cardContent;
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(24),
        child: cardContent,
      ),
    );
  }

  Widget _buildMetricTile({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              color: AppColors.textBody,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeeklyBarChart() {
    final maxCount = summary.dailyCounts.fold<int>(
      1,
      (prev, count) => count > prev ? count : prev,
    );
    const double maxBarHeight = 36;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(7, (index) {
        final count = summary.dailyCounts[index];
        final day = summary.days[index];
        final isToday = index == 6;
        final weekdayLabel = _koreanWeekdays[day.weekday - 1];
        final double barHeight =
            count == 0 ? 5 : (count / maxCount) * maxBarHeight;

        return Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (count > 0)
                Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    color: isToday ? AppColors.secondary : AppColors.textBody,
                  ),
                )
              else
                const SizedBox(height: 14),
              const SizedBox(height: 4),
              Container(
                width: compact ? 16 : 20,
                height: barHeight,
                decoration: BoxDecoration(
                  color: count == 0
                      ? const Color(0xFFE5E7EB)
                      : (isToday
                          ? AppColors.primary
                          : AppColors.primary.withValues(alpha: 0.45)),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                isToday ? '오늘' : weekdayLabel,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                  color: isToday ? AppColors.secondary : AppColors.textBody,
                ),
              ),
            ],
          ),
        );
      }),
    );
  }
}
