import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/food_analysis_result.dart';
import '../models/meal.dart';
import '../repositories/food_repository.dart';
import '../services/diet_pdf_service.dart';
import '../theme/app_theme.dart';
import '../utils/logger.dart';
import '../utils/meal_image_storage.dart';
import '../utils/share_helper.dart';
import '../widgets/google_banner_ad.dart';
import 'meal_history_screen.dart';

class RecommendationsScreen extends StatefulWidget {
  final File imageFile;
  final List<String> healthConditions;

  const RecommendationsScreen({
    super.key,
    required this.imageFile,
    required this.healthConditions,
  });

  @override
  State<RecommendationsScreen> createState() => _RecommendationsScreenState();
}

class _RecommendationsScreenState extends State<RecommendationsScreen> {
  final FoodRepository _foodRepository = FoodRepository();
  final Set<String> _selectedFoodNames = {};

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isSharingPdf = false;
  bool _hasError = false;
  String _errorMessage = '';
  FoodAnalysisResult? _analysisResult;

  @override
  void initState() {
    super.initState();
    _analyzeFood();
  }

  Future<void> _analyzeFood() async {
    try {
      setState(() {
        _isLoading = true;
        _hasError = false;
        _selectedFoodNames.clear();
      });

      AppLogger.info('AI 3초 식단 신호등 분석 시작...');
      AppLogger.info('건강 조건: ${widget.healthConditions.join(', ')}');

      final analysisResult = await _foodRepository.analyzeFood(
        widget.imageFile,
        widget.healthConditions,
      );

      final sortedRecs = List<FoodRecommendation>.from(
        analysisResult.recommendations,
      )..sort((a, b) => b.compatibilityScore.compareTo(a.compatibilityScore));

      final normalizedResult = FoodAnalysisResult(
        recognizedFood: analysisResult.recognizedFood.isEmpty
            ? '음식 분석 결과'
            : analysisResult.recognizedFood,
        evaluation: analysisResult.evaluation.isEmpty
            ? '현재 건강 기준에 맞춰 식단을 분석했습니다.'
            : analysisResult.evaluation,
        recommendations: sortedRecs,
        photoType: analysisResult.photoType,
        trafficLight: analysisResult.trafficLight,
        headline: analysisResult.headline,
        eatingTips: analysisResult.eatingTips,
        cautionPoints: analysisResult.cautionPoints,
        avoidFoods: analysisResult.avoidFoods,
      );

      // For a single meal/label photo (or when only 1 recommendation exists),
      // auto-select the top dish so saving to history is literally 1 tap.
      final preselected = <String>{};
      if (sortedRecs.isNotEmpty &&
          (normalizedResult.photoType != AnalysisPhotoType.menu ||
              sortedRecs.length == 1)) {
        preselected.add(sortedRecs.first.name);
      }

      if (!mounted) return;
      setState(() {
        _analysisResult = normalizedResult;
        _selectedFoodNames
          ..clear()
          ..addAll(preselected);
        _isLoading = false;
      });
    } catch (e) {
      AppLogger.error('음식 분석 오류', e);
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = '사진을 분석하는 중 오류가 발생했습니다: $e';
      });
    }
  }

  void _showErrorDialog(String message) {
    showDialog(
      context: context,
      builder: (BuildContext context) => AlertDialog(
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

  double? _calculateSelectedAverageScore() {
    final result = _analysisResult;
    if (result == null) return null;

    final selectedRecs = result.recommendations
        .where((rec) => _selectedFoodNames.contains(rec.name))
        .toList();
    if (selectedRecs.isEmpty) {
      return result.primaryScore;
    }
    final total = selectedRecs.fold<double>(
      0.0,
      (sum, rec) => sum + rec.compatibilityScore,
    );
    return (total / selectedRecs.length).clamp(0.0, 1.0);
  }

  String _resolvedSaveMealName() {
    if (_selectedFoodNames.isNotEmpty) {
      return _selectedFoodNames.join(', ');
    }
    return _analysisResult?.recognizedFood ?? '식사 기록';
  }

  String _resolvedSaveDescription() {
    final result = _analysisResult;
    if (result == null) return '';

    final selectedRecs = result.recommendations
        .where((rec) => _selectedFoodNames.contains(rec.name))
        .toList();

    final buffer = StringBuffer();
    if (result.headline.isNotEmpty) {
      buffer.writeln('[${result.trafficLight.label}] ${result.headline}');
    }
    if (selectedRecs.isNotEmpty) {
      buffer.writeln(
        selectedRecs.map((rec) => '${rec.name}: ${rec.description}').join('\n\n'),
      );
    } else if (result.evaluation.isNotEmpty) {
      buffer.writeln(result.evaluation);
    }
    if (result.eatingTips.isNotEmpty) {
      buffer.writeln('\n섭취 팁: ${result.eatingTips.join(' / ')}');
    }
    return buffer.toString().trim();
  }

  Future<void> _showSaveMealSheet() async {
    final result = _analysisResult;
    if (result == null) return;

    if (result.photoType == AnalysisPhotoType.menu &&
        result.recommendations.length > 1 &&
        _selectedFoodNames.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('먹기로 고른 메뉴를 한 개 이상 탭해서 선택해주세요')),
      );
      return;
    }

    final avgScore = _calculateSelectedAverageScore();
    final saveName = _resolvedSaveMealName();
    MealType selectedMealType = MealType.inferFromDateTime(DateTime.now());
    final memoController = TextEditingController();

    final sheetResult =
        await showModalBottomSheet<({MealType mealType, String memo})>(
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
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '식사 기록 저장',
                            style: Theme.of(context)
                                .textTheme
                                .titleLarge
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (avgScore != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.chipBackground,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(
                              '적합도 ${(avgScore * 100).round()}%',
                              style: const TextStyle(
                                color: AppColors.secondary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      saveName,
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
                            color: isSelected
                                ? Colors.white
                                : AppColors.textPrimary,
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
                      '메모 (선택)',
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
                      maxLines: 2,
                      decoration: InputDecoration(
                        hintText: '예: 채소 먼저 먹고 국물은 절반 남김',
                        hintStyle:
                            TextStyle(color: Colors.grey.shade400, fontSize: 14),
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
                        icon: const Icon(Icons.bookmark_added_rounded),
                        label: const Text('기록 저장하기'),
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

    if (sheetResult != null) {
      await _persistMeal(
        mealType: sheetResult.mealType,
        memo: sheetResult.memo,
      );
    }
  }

  Future<void> _persistMeal({
    required MealType mealType,
    required String memo,
  }) async {
    AppLogger.info('식사 저장 시작 (${mealType.label})');

    try {
      setState(() => _isSaving = true);

      if (!await widget.imageFile.exists()) {
        if (mounted) {
          setState(() => _isSaving = false);
          _showErrorDialog('이미지 파일이 없어 저장할 수 없습니다');
        }
        return;
      }

      final String relativeImagePath =
          await MealImageStorage.saveCompressedMealImage(widget.imageFile);
      final double? averageScore = _calculateSelectedAverageScore();

      final meal = Meal(
        name: _resolvedSaveMealName(),
        description: _resolvedSaveDescription(),
        imagePath: relativeImagePath,
        date: DateTime.now(),
        healthConditions: widget.healthConditions,
        compatibilityScore: averageScore,
        mealType: mealType,
        memo: memo,
      );

      final int mealId = await _foodRepository.saveMeal(meal);
      AppLogger.info('저장된 식사 ID: $mealId');

      if (!mounted) return;
      setState(() => _isSaving = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${mealType.label} 식사 기록이 저장되었습니다'),
          action: SnackBarAction(
            label: '기록 보기',
            onPressed: _viewMealHistory,
          ),
        ),
      );
    } catch (e) {
      AppLogger.error('식사 저장 오류', e);
      if (mounted) {
        setState(() => _isSaving = false);
        _showErrorDialog('식사 정보를 저장하는 중 오류가 발생했습니다: $e');
      }
    }
  }

  void _viewMealHistory() {
    if (_isLoading || _isSaving) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('식사 저장 중입니다. 잠시 기다려주세요.')),
      );
      return;
    }

    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (BuildContext context) =>
            const MealHistoryScreen(refreshOnShow: true),
      ),
    );
  }

  Future<void> _shareAnalysisPdf() async {
    final result = _analysisResult;
    if (_isSharingPdf || _isLoading || _hasError || result == null) return;
    setState(() => _isSharingPdf = true);

    try {
      final pdfBytes = await DietPdfService.generateAnalysisResultPdf(
        analysisResult: result,
        healthConditions: widget.healthConditions,
        imageFile: widget.imageFile,
        selectedFoodNames: _selectedFoodNames,
      );
      final pdfFile = await DietPdfService.savePdfToTempFile(
        pdfBytes,
        filePrefix: 'whateat_analysis',
      );
      if (!mounted) return;

      await shareFileWithOrigin(
        context,
        file: pdfFile,
        mimeType: 'application/pdf',
        subject: 'What Eat AI 식단 신호등 결과',
        text:
            '[${result.trafficLight.label}] ${result.headline.isNotEmpty ? result.headline : result.recognizedFood}',
      );
    } catch (e) {
      AppLogger.error('분석 결과 PDF 공유 오류', e);
      if (mounted) {
        _showErrorDialog('PDF 리포트를 만드는 중 오류가 발생했습니다: $e');
      }
    } finally {
      if (mounted) {
        setState(() => _isSharingPdf = false);
      }
    }
  }

  void _toggleFoodSelection(String foodName) {
    setState(() {
      if (_selectedFoodNames.contains(foodName)) {
        _selectedFoodNames.remove(foodName);
      } else {
        _selectedFoodNames.add(foodName);
      }
    });
  }

  Color _trafficColor(TrafficLightStatus status) {
    switch (status) {
      case TrafficLightStatus.green:
        return const Color(0xFF16A34A);
      case TrafficLightStatus.yellow:
        return const Color(0xFFD97706);
      case TrafficLightStatus.red:
        return const Color(0xFFDC2626);
    }
  }

  Color _trafficSoftBg(TrafficLightStatus status) {
    switch (status) {
      case TrafficLightStatus.green:
        return const Color(0xFFF0FDF4);
      case TrafficLightStatus.yellow:
        return const Color(0xFFFFFBEB);
      case TrafficLightStatus.red:
        return const Color(0xFFFEF2F2);
    }
  }

  Color _trafficBorderColor(TrafficLightStatus status) {
    switch (status) {
      case TrafficLightStatus.green:
        return const Color(0xFFBBF7D0);
      case TrafficLightStatus.yellow:
        return const Color(0xFFFDE68A);
      case TrafficLightStatus.red:
        return const Color(0xFFFECACA);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _analysisResult;
    final bool canSharePdf = !_isLoading && !_hasError && result != null;
    final bool showSaveBar = !_isLoading && !_hasError && result != null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark,
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AppBar(
          backgroundColor: Colors.white.withValues(alpha: 0.88),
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
            'AI 식단 신호등',
            style: TextStyle(fontWeight: FontWeight.bold),
          ),
          actions: [
            if (canSharePdf)
              IconButton(
                icon: _isSharingPdf
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: AppColors.primary,
                        ),
                      )
                    : const Icon(Icons.picture_as_pdf_rounded),
                onPressed: _isSharingPdf ? null : _shareAnalysisPdf,
                tooltip: '분석 결과 PDF 공유',
              ),
            IconButton(
              icon: const Icon(Icons.history_rounded),
              onPressed: _viewMealHistory,
              tooltip: '식사 기록 보기',
            ),
          ],
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFE8FBF6),
                Color(0xFFF8F9FB),
              ],
              stops: [0.0, 0.4],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: _isLoading
                ? _buildLoadingView()
                : _hasError || result == null
                    ? _buildErrorView()
                    : Column(
                        children: [
                          Expanded(child: _buildResultView(result)),
                          if (showSaveBar) _buildBottomSaveBar(result),
                        ],
                      ),
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: AppColors.primary),
            const SizedBox(height: 18),
            const Text(
              '사진 유형과 식단 신호등을 판독 중이에요',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              '밥상 · 메뉴판 · 영양성분표를 자동으로 구분하고 있어요',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            const GoogleBannerAd(),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomSaveBar(FoodAnalysisResult result) {
    final avgScore = _calculateSelectedAverageScore();
    final bool needsMenuSelection =
        result.photoType == AnalysisPhotoType.menu &&
            result.recommendations.length > 1 &&
            _selectedFoodNames.isEmpty;

    final String buttonText;
    if (_isSaving) {
      buttonText = '기록 저장 중...';
    } else if (needsMenuSelection) {
      buttonText = '먹을 메뉴를 위에서 탭해 선택하세요';
    } else if (_selectedFoodNames.length > 1) {
      buttonText =
          '선택한 ${_selectedFoodNames.length}개 식사 기록하기${avgScore != null ? ' (${(avgScore * 100).round()}%)' : ''}';
    } else {
      buttonText =
          '이 식사 기록하기${avgScore != null ? ' (적합도 ${(avgScore * 100).round()}%)' : ''}';
    }

    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        12,
        20,
        12 + MediaQuery.of(context).padding.bottom,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.06),
            blurRadius: 16,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton.icon(
          onPressed: (_isSaving || needsMenuSelection) ? null : _showSaveMealSheet,
          icon: _isSaving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.bookmark_add_rounded),
          label: Text(buttonText),
        ),
      ),
    );
  }

  Widget _buildErrorView() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              color: AppColors.error,
              size: 64,
            ),
            const SizedBox(height: 16),
            Text(
              _errorMessage.isEmpty
                  ? '사진을 분석하는 중 오류가 발생했습니다.'
                  : _errorMessage,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _analyzeFood,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('다시 분석하기'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildResultView(FoodAnalysisResult result) {
    final recommendations = result.recommendations;
    final trafficColor = _trafficColor(result.trafficLight);

    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Captured Photo with detected photoType overlay badge
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(22),
                  child: SizedBox(
                    height: 195,
                    width: double.infinity,
                    child: Image.file(
                      widget.imageFile,
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.68),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _photoTypeIcon(result.photoType),
                          size: 14,
                          color: Colors.white,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          result.photoType.badgeLabel,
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
                Positioned(
                  top: 12,
                  right: 12,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: trafficColor,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      result.trafficLight.label,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 2. Traffic Light Hero Verdict Card
          _buildTrafficLightHeroCard(result),

          // 3. Actionable Eating Tips ("이렇게 드시면 좋아요")
          if (result.eatingTips.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildEatingTipsCard(result.eatingTips),
          ],

          // 4. Avoid Foods / Watch-out Card
          if (result.avoidFoods.isNotEmpty) ...[
            const SizedBox(height: 12),
            _buildAvoidFoodsCard(result),
          ],

          const SizedBox(height: 12),
          const GoogleBannerAd(),

          // 5. Recommendations / Item Breakdown
          if (recommendations.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 18, 18, 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      result.photoType.recommendationsHeading,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: AppColors.secondary,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.3,
                          ),
                    ),
                  ),
                  Text(
                    result.photoType == AnalysisPhotoType.menu
                        ? '탭해서 기록 선택'
                        : '${recommendations.length}개 항목',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.grey.shade600,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
            ...recommendations.asMap().entries.map(
                  (entry) => _buildRecommendationCard(
                    entry.value,
                    rank: entry.key + 1,
                  ),
                ),
          ] else
            Padding(
              padding: const EdgeInsets.all(20),
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  children: [
                    Text(
                      '별도의 추천 메뉴 목록은 없지만 아래 버튼으로 현재 식사를 바로 기록할 수 있어요.',
                      style: TextStyle(
                        fontSize: 13.5,
                        color: Colors.grey.shade700,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _analyzeFood,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: const Text('다시 분석하기'),
                    ),
                  ],
                ),
              ),
            ),

          // 6. Compact Medical Disclaimer
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: Colors.orange.shade50,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: Colors.orange.shade200),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: Colors.orange.shade800,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '본 AI 분석 결과는 식단 선택을 돕는 참고용 정보이며 의학적 진단이나 처방을 대체하지 않습니다.',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.orange.shade900,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrafficLightHeroCard(FoodAnalysisResult result) {
    final status = result.trafficLight;
    final mainColor = _trafficColor(status);
    final softBg = _trafficSoftBg(status);
    final borderColor = _trafficBorderColor(status);
    final headlineText = result.headline.isNotEmpty
        ? result.headline
        : status.defaultSubtitle;

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: borderColor, width: 1.4),
        boxShadow: [
          BoxShadow(
            color: mainColor.withValues(alpha: 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: softBg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                _TrafficLightLamp(status: status),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.label,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          color: mainColor,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        headlineText,
                        style: const TextStyle(
                          fontSize: 16.5,
                          fontWeight: FontWeight.w800,
                          color: AppColors.textPrimary,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Text(
            result.recognizedFood,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            result.evaluation,
            style: TextStyle(
              fontSize: 14,
              color: Colors.grey.shade700,
              height: 1.55,
            ),
          ),
          if (result.cautionPoints.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: result.cautionPoints
                  .map(
                    (point) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF7ED),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFFED7AA)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.warning_amber_rounded,
                            size: 13,
                            color: Color(0xFFC2410C),
                          ),
                          const SizedBox(width: 4),
                          Text(
                            point,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF9A3412),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
          if (widget.healthConditions.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Divider(height: 1),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: widget.healthConditions
                  .map(
                    (condition) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: AppColors.chipBackground,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        condition,
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: AppColors.secondary,
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildEatingTipsCard(List<String> tips) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFF0FDF8),
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: const Color(0xFFB2DFDB)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(
                Icons.tips_and_updates_rounded,
                color: AppColors.secondary,
                size: 20,
              ),
              SizedBox(width: 8),
              Text(
                '이렇게 드시면 훨씬 좋아요',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.secondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...tips.asMap().entries.map((entry) {
            return Padding(
              padding: EdgeInsets.only(
                bottom: entry.key == tips.length - 1 ? 0 : 8,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 20,
                    height: 20,
                    margin: const EdgeInsets.only(top: 1),
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(
                      color: AppColors.primary,
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '${entry.key + 1}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      entry.value,
                      style: const TextStyle(
                        fontSize: 13.8,
                        color: AppColors.textPrimary,
                        height: 1.45,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildAvoidFoodsCard(FoodAnalysisResult result) {
    final String heading;
    switch (result.photoType) {
      case AnalysisPhotoType.menu:
        heading = '피하면 좋은 메뉴';
        break;
      case AnalysisPhotoType.nutritionLabel:
        heading = '주의해야 할 성분 · 원재료';
        break;
      case AnalysisPhotoType.meal:
      case AnalysisPhotoType.unknown:
        heading = '덜어내거나 줄이면 좋은 요소';
        break;
    }

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.block_rounded,
                color: Color(0xFFDC2626),
                size: 18,
              ),
              const SizedBox(width: 7),
              Text(
                heading,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFB91C1C),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: result.avoidFoods
                .map(
                  (item) => Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFCA5A5)),
                    ),
                    child: Text(
                      item,
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF991B1B),
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildRecommendationCard(
    FoodRecommendation recommendation, {
    required int rank,
  }) {
    final bool isSelected = _selectedFoodNames.contains(recommendation.name);
    final int compatibilityPercentage =
        (recommendation.compatibilityScore * 100).round();
    final TrafficLightStatus itemLight = recommendation.trafficLight;
    final Color statusColor = _trafficColor(itemLight);

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isSelected ? AppColors.secondary : Colors.grey.shade200,
          width: isSelected ? 2.2 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: isSelected
                ? AppColors.secondary.withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.03),
            blurRadius: isSelected ? 14 : 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _toggleFoodSelection(recommendation.name),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.14),
                      shape: BoxShape.circle,
                    ),
                    child: Text(
                      '$rank',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: statusColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      recommendation.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: statusColor,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$compatibilityPercentage%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    isSelected
                        ? Icons.check_circle_rounded
                        : Icons.radio_button_unchecked_rounded,
                    color: isSelected
                        ? AppColors.secondary
                        : Colors.grey.shade400,
                    size: 24,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: recommendation.compatibilityScore.clamp(0.0, 1.0),
                  minHeight: 7,
                  backgroundColor: Colors.grey.shade200,
                  valueColor: AlwaysStoppedAnimation<Color>(statusColor),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                recommendation.description,
                style: TextStyle(
                  fontSize: 13.8,
                  color: Colors.grey.shade800,
                  height: 1.5,
                ),
              ),
              if (recommendation.source.isNotEmpty)
                _buildSourceWidget(recommendation.source),
            ],
          ),
        ),
      ),
    );
  }

  IconData _photoTypeIcon(AnalysisPhotoType type) {
    switch (type) {
      case AnalysisPhotoType.meal:
        return Icons.restaurant_rounded;
      case AnalysisPhotoType.menu:
        return Icons.menu_book_rounded;
      case AnalysisPhotoType.nutritionLabel:
        return Icons.fact_check_outlined;
      case AnalysisPhotoType.unknown:
        return Icons.auto_awesome_rounded;
    }
  }

  Widget _buildSourceWidget(String sourceText) {
    final String langCode = ui.PlatformDispatcher.instance.locale.languageCode;
    final String noSourceText =
        langCode == 'ko' ? '출처 정보 없음' : 'Source information not available';
    final String generalSourceBaseText = langCode == 'ko'
        ? '일반적인 식단 지침 보기 (AHA)'
        : 'View general dietary guidelines (AHA)';
    final String specificSourceBaseText =
        langCode == 'ko' ? '출처 링크' : 'Source link';
    const String generalSourceUrl =
        'https://www.heart.org/en/healthy-living/healthy-eating/eat-smart/nutrition-basics/aha-dietary-recommendations';

    if (sourceText.trim().isEmpty || sourceText.contains('출처 정보 없음')) {
      return Padding(
        padding: const EdgeInsets.only(top: 8.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.source_outlined, size: 15, color: Colors.grey),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                noSourceText,
                style: const TextStyle(
                  fontSize: 12,
                  fontStyle: FontStyle.italic,
                  color: Colors.grey,
                ),
              ),
            ),
          ],
        ),
      );
    }

    const urlPattern = r'^(https?:\/\/)?([\w\-]+\.)+[\w\-]+(\/[\w\-./?%&=]*)?$';
    final regex = RegExp(urlPattern);
    final isUrlOnly = regex.hasMatch(sourceText.trim());
    String? specificUrl;
    String summary = sourceText;
    bool useGeneralSource = false;

    if (isUrlOnly) {
      specificUrl = sourceText.trim();
      summary = specificSourceBaseText;
    } else {
      final urlMatch =
          RegExp(r'\(URL:\s*(https?://[^\)]+)\)').firstMatch(sourceText);
      if (urlMatch != null) {
        specificUrl = urlMatch.group(1);
        summary = sourceText.substring(0, urlMatch.start).trim();
      } else {
        summary = sourceText;
        useGeneralSource = true;
      }
    }

    if (useGeneralSource || specificUrl == null) {
      final displaySummary = summary.isNotEmpty
          ? '$summary ($generalSourceBaseText)'
          : generalSourceBaseText;
      return _buildGeneralSourceLink(displaySummary, generalSourceUrl);
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.source_outlined, size: 15, color: Colors.grey),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  summary.isNotEmpty ? summary : specificSourceBaseText,
                  style: const TextStyle(
                    fontSize: 12,
                    fontStyle: FontStyle.italic,
                    color: Colors.grey,
                  ),
                ),
                GestureDetector(
                  onTap: () => _launchUrl(specificUrl!, context),
                  child: Text(
                    specificUrl,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Colors.blue,
                      decoration: TextDecoration.underline,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGeneralSourceLink(String text, String url) {
    return Padding(
      padding: const EdgeInsets.only(top: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.source_outlined, size: 15, color: Colors.grey),
          const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
              onTap: () => _launchUrl(url, context),
              child: Text(
                text,
                style: const TextStyle(
                  fontSize: 12,
                  color: Colors.blue,
                  decoration: TextDecoration.underline,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _launchUrl(String urlString, BuildContext context) async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final Uri? uri = Uri.tryParse(urlString);

    if (uri == null) {
      AppLogger.error('Invalid URL format: $urlString');
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text('잘못된 형식의 링크입니다: $urlString')),
      );
      return;
    }

    try {
      if (await canLaunchUrl(uri)) {
        final bool launched = await launchUrl(
          uri,
          mode: LaunchMode.externalApplication,
        );
        if (!launched) {
          scaffoldMessenger.showSnackBar(
            SnackBar(content: Text('링크를 열 수 없습니다: $urlString')),
          );
        }
      } else {
        scaffoldMessenger.showSnackBar(
          SnackBar(content: Text('링크를 여는 중 오류 발생: $urlString')),
        );
      }
    } catch (e) {
      AppLogger.error('Error launching URL: $urlString', e);
      scaffoldMessenger.showSnackBar(
        SnackBar(content: Text('링크를 여는 중 오류 발생: $e')),
      );
    }
  }
}

class _TrafficLightLamp extends StatelessWidget {
  final TrafficLightStatus status;

  const _TrafficLightLamp({required this.status});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _bulb(
            color: const Color(0xFFEF4444),
            active: status == TrafficLightStatus.red,
          ),
          const SizedBox(height: 5),
          _bulb(
            color: const Color(0xFFF59E0B),
            active: status == TrafficLightStatus.yellow,
          ),
          const SizedBox(height: 5),
          _bulb(
            color: const Color(0xFF22C55E),
            active: status == TrafficLightStatus.green,
          ),
        ],
      ),
    );
  }

  Widget _bulb({required Color color, required bool active}) {
    return Container(
      width: 14,
      height: 14,
      decoration: BoxDecoration(
        color: active ? color : color.withValues(alpha: 0.22),
        shape: BoxShape.circle,
        boxShadow: active
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.7),
                  blurRadius: 8,
                  spreadRadius: 1,
                ),
              ]
            : null,
      ),
    );
  }
}