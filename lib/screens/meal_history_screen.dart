import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import '../models/diet_summary.dart';
import '../models/meal.dart';
import '../repositories/food_repository.dart';
import '../theme/app_theme.dart';
import '../utils/logger.dart';
import '../utils/meal_image_storage.dart';
import '../widgets/photo_viewer_screen.dart';
import '../widgets/weekly_diet_summary_card.dart';

class MealHistoryScreen extends StatefulWidget {
  final bool refreshOnShow;

  const MealHistoryScreen({
    super.key,
    this.refreshOnShow = false,
  });

  @override
  State<MealHistoryScreen> createState() => _MealHistoryScreenState();
}

class _MealHistoryScreenState extends State<MealHistoryScreen>
    with WidgetsBindingObserver {
  static const List<String> _koreanWeekdays = ['월', '화', '수', '목', '금', '토', '일'];

  final FoodRepository _foodRepository = FoodRepository();
  List<Meal> _meals = [];
  String? _documentsDirPath;
  MealType? _selectedFilter;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadMealHistory();
    });
  }

  @override
  void didUpdateWidget(MealHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshOnShow) {
      _loadMealHistory();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadMealHistory();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _loadMealHistory() async {
    try {
      if (mounted) {
        setState(() => _isLoading = true);
      }

      final results = await Future.wait([
        _foodRepository.getMealHistory(),
        _documentsDirPath != null
            ? Future.value(_documentsDirPath!)
            : MealImageStorage.getDocumentsDirPath(),
      ]);

      final meals = results[0] as List<Meal>;
      final docsDir = results[1] as String;

      if (mounted) {
        setState(() {
          _meals = meals;
          _documentsDirPath = docsDir;
          _isLoading = false;
        });
      }
    } catch (e, stack) {
      AppLogger.error('식사 기록 불러오기 오류', e, stack);
      if (mounted) {
        setState(() => _isLoading = false);
        _showErrorDialog('식사 기록을 불러오는 중 오류가 발생했습니다.');
      }
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('오류'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('확인'),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteMeal(int id) async {
    try {
      await _foodRepository.deleteMeal(id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('식사 기록이 삭제되었습니다')),
      );
      await _loadMealHistory();
    } catch (e, stack) {
      AppLogger.error('식사 삭제 오류', e, stack);
      if (mounted) {
        _showErrorDialog('식사 기록을 삭제하는 중 오류가 발생했습니다.');
      }
    }
  }

  Future<void> _editMeal(Meal meal) async {
    if (meal.id == null) return;

    MealType selectedMealType = meal.mealType;
    final memoController = TextEditingController(text: meal.memo);

    final result = await showModalBottomSheet<({MealType mealType, String memo})>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final bottomInset = MediaQuery.of(context).viewInsets.bottom;
            return Container(
              padding: EdgeInsets.fromLTRB(24, 16, 24, 24 + bottomInset),
              decoration: const BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: Colors.grey.shade300,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      '식사 기록 수정',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      meal.name,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                            color: AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      '끼니 구분',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: MealType.values.map((type) {
                        final isSelected = selectedMealType == type;
                        return ChoiceChip(
                          label: Text(type.label),
                          selected: isSelected,
                          onSelected: (_) {
                            setSheetState(() {
                              selectedMealType = type;
                            });
                          },
                          selectedColor: AppColors.primary,
                          backgroundColor: AppColors.background,
                          labelStyle: TextStyle(
                            color: isSelected ? Colors.white : AppColors.textPrimary,
                            fontWeight: FontWeight.w600,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 20),
                    const Text(
                      '메모',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: memoController,
                      maxLength: 150,
                      maxLines: 3,
                      decoration: InputDecoration(
                        hintText: '식사에 대한 메모를 입력하세요',
                        hintStyle: TextStyle(color: Colors.grey.shade400, fontSize: 14),
                        filled: true,
                        fillColor: AppColors.background,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(16),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 14,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          Navigator.pop(sheetContext, (
                            mealType: selectedMealType,
                            memo: memoController.text.trim(),
                          ));
                        },
                        icon: const Icon(Icons.check_rounded),
                        label: const Text('수정 저장'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    memoController.dispose();

    if (result != null) {
      final updatedMeal = meal.copyWith(
        mealType: result.mealType,
        memo: result.memo,
      );
      await _foodRepository.updateMeal(updatedMeal);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('식사 기록이 수정되었습니다')),
      );
      await _loadMealHistory();
    }
  }

  List<Meal> get _filteredMeals {
    if (_selectedFilter == null) return _meals;
    return _meals.where((meal) => meal.mealType == _selectedFilter).toList();
  }

  String _formatDateHeader(DateTime date) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diffDays = today.difference(target).inDays;

    if (diffDays == 0) return '오늘';
    if (diffDays == 1) return '어제';
    final weekday = _koreanWeekdays[date.weekday - 1];
    return '${DateFormat('yyyy.MM.dd').format(date)} ($weekday)';
  }

  Color _scoreBadgeColor(double score) {
    if (score >= 0.8) return AppColors.secondary;
    if (score >= 0.6) return const Color(0xFFD97706);
    return AppColors.error;
  }

  @override
  Widget build(BuildContext context) {
    final summary = WeeklyDietSummary.fromMeals(_meals);
    final filteredMeals = _filteredMeals;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.white.withValues(alpha: 0.85),
          elevation: 0,
          flexibleSpace: ClipRRect(
            child: BackdropFilter(
              filter: ui.ImageFilter.blur(sigmaX: 10, sigmaY: 10),
              child: Container(color: Colors.transparent),
            ),
          ),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded),
            onPressed: () => Navigator.of(context).pop(),
          ),
          title: const Text(
            '식사 기록',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFF0FDF8),
                Color(0xFFF8F9FB),
              ],
              stops: [0.0, 0.4],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: _isLoading
                ? const Center(
                    child: CircularProgressIndicator(color: AppColors.primary),
                  )
                : RefreshIndicator(
                    onRefresh: _loadMealHistory,
                    color: AppColors.primary,
                    child: _meals.isEmpty
                        ? _buildEmptyState()
                        : ListView(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
                            physics: const AlwaysScrollableScrollPhysics(
                              parent: BouncingScrollPhysics(),
                            ),
                            children: [
                              WeeklyDietSummaryCard(
                                summary: summary,
                                compact: false,
                              ),
                              const SizedBox(height: 16),
                              _buildFilterChips(),
                              const SizedBox(height: 8),
                              if (filteredMeals.isEmpty)
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 48),
                                  child: Center(
                                    child: Text(
                                      '${_selectedFilter?.label ?? ''} 기록이 아직 없습니다',
                                      style: TextStyle(
                                        fontSize: 15,
                                        color: Colors.grey.shade600,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                )
                              else
                                ..._buildGroupedMealWidgets(filteredMeals),
                            ],
                          ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(
        parent: BouncingScrollPhysics(),
      ),
      children: [
        SizedBox(
          height: MediaQuery.of(context).size.height * 0.65,
          child: Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.restaurant_menu_rounded,
                  size: 80,
                  color: Colors.grey.shade300,
                ),
                const SizedBox(height: 16),
                Text(
                  '아직 기록된 식사가 없습니다',
                  style: TextStyle(
                    fontSize: 18,
                    color: Colors.grey.shade600,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '식단 추천 후 음식을 저장하면 주간 식단을 관리할 수 있어요',
                  style: TextStyle(
                    fontSize: 13,
                    color: Colors.grey.shade500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFilterChips() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      physics: const BouncingScrollPhysics(),
      child: Row(
        children: [
          _buildFilterChip(
            label: '전체 (${_meals.length})',
            selected: _selectedFilter == null,
            onTap: () => setState(() => _selectedFilter = null),
          ),
          ...MealType.values.map((type) {
            final count = _meals.where((m) => m.mealType == type).length;
            return Padding(
              padding: const EdgeInsets.only(left: 8),
              child: _buildFilterChip(
                label: '${type.label} ($count)',
                selected: _selectedFilter == type,
                onTap: () => setState(() => _selectedFilter = type),
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildFilterChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      onSelected: (_) => onTap(),
      selectedColor: AppColors.primary,
      backgroundColor: Colors.white,
      labelStyle: TextStyle(
        color: selected ? Colors.white : AppColors.textPrimary,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
      side: BorderSide(
        color: selected ? AppColors.primary : Colors.grey.shade200,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
    );
  }

  List<Widget> _buildGroupedMealWidgets(List<Meal> meals) {
    final widgets = <Widget>[];
    String? lastDateKey;

    for (final meal in meals) {
      final dateKey = DateFormat('yyyy-MM-dd').format(meal.date);
      if (dateKey != lastDateKey) {
        lastDateKey = dateKey;
        widgets.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
            child: Text(
              _formatDateHeader(meal.date),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: AppColors.secondary,
              ),
            ),
          ),
        );
      }
      widgets.add(_buildMealCard(meal));
    }

    return widgets;
  }

  Widget _buildMealCard(Meal meal) {
    final File? resolvedImageFile = _documentsDirPath != null
        ? MealImageStorage.resolveImageFileSync(
            meal.imagePath,
            documentsDirPath: _documentsDirPath!,
          )
        : null;
    final bool hasLegacyBlob = meal.imageData != null && meal.imageData!.isNotEmpty;
    final bool canShowImage = resolvedImageFile != null || hasLegacyBlob;

    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            onTap: canShowImage
                ? () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => PhotoViewerScreen(
                          imagePath: resolvedImageFile?.path,
                          imageData: resolvedImageFile == null && hasLegacyBlob
                              ? Uint8List.fromList(meal.imageData!)
                              : null,
                        ),
                      ),
                    );
                  }
                : null,
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                  child: SizedBox(
                    height: 190,
                    width: double.infinity,
                    child: resolvedImageFile != null
                        ? Image.file(
                            resolvedImageFile,
                            fit: BoxFit.cover,
                            errorBuilder: (context, error, stackTrace) =>
                                _buildImagePlaceholder(),
                          )
                        : hasLegacyBlob
                            ? Image.memory(
                                Uint8List.fromList(meal.imageData!),
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) =>
                                    _buildImagePlaceholder(),
                              )
                            : _buildImagePlaceholder(),
                  ),
                ),
                Positioned(
                  top: 14,
                  left: 14,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: AppColors.primary.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          meal.mealType.label,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.58),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Text(
                          DateFormat('HH:mm').format(meal.date),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (meal.compatibilityScore != null)
                  Positioned(
                    top: 14,
                    right: 14,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _scoreBadgeColor(meal.compatibilityScore!)
                            .withValues(alpha: 0.92),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.verified_rounded,
                            size: 13,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            '적합도 ${(meal.compatibilityScore! * 100).round()}%',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(20.0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        meal.name,
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.bold,
                              letterSpacing: -0.5,
                            ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.edit_outlined,
                        color: AppColors.secondary,
                        size: 20,
                      ),
                      onPressed: () => _editMeal(meal),
                      tooltip: '끼니/메모 수정',
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.delete_outline_rounded,
                        color: AppColors.error,
                        size: 22,
                      ),
                      onPressed: () => _confirmDelete(meal),
                      tooltip: '삭제',
                    ),
                  ],
                ),
                if (meal.memo.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF0FDF8),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: AppColors.primary.withValues(alpha: 0.25),
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.sticky_note_2_outlined,
                          size: 16,
                          color: AppColors.secondary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            meal.memo,
                            style: const TextStyle(
                              fontSize: 13,
                              color: AppColors.textPrimary,
                              height: 1.4,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  meal.description,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Colors.grey.shade700,
                        height: 1.5,
                      ),
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                if (meal.healthConditions.isNotEmpty) ...[
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 14),
                    child: Divider(height: 1),
                  ),
                  const Text(
                    '고려한 건강 상태',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                      color: Colors.grey,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8.0,
                    runSpacing: 8.0,
                    children: meal.healthConditions
                        .map(
                          (condition) => Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.chipBackground,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: const Color(0xFFB2DFDB)),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.health_and_safety_rounded,
                                  size: 13,
                                  color: AppColors.secondary,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  condition,
                                  style: const TextStyle(
                                    color: AppColors.secondary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildImagePlaceholder() {
    return Container(
      color: AppColors.background,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.restaurant_rounded, size: 48, color: Colors.grey.shade400),
          const SizedBox(height: 8),
          Text(
            '이미지 없음',
            style: TextStyle(
              color: Colors.grey.shade500,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  void _confirmDelete(Meal meal) {
    if (meal.id == null) return;
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('식사 기록 삭제'),
        content: const Text('이 식사 기록을 삭제하시겠습니까?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('취소'),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _deleteMeal(meal.id!);
            },
            child: const Text('삭제', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
  }
}