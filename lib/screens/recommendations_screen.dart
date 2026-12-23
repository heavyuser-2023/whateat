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
    Key? key,
    required this.imageFile,
    required this.healthConditions,
  }) : super(key: key);

  @override
  _RecommendationsScreenState createState() => _RecommendationsScreenState();
}

class _RecommendationsScreenState extends State<RecommendationsScreen> {
  final FoodRepository _foodRepository = FoodRepository();
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isSharingPdf = false;
  bool _hasError = false;
  String _errorMessage = '';
  List<FoodRecommendation> _recommendations = [];
  Set<String> _selectedFoodNames = {};
  String _recognizedFood = '';
  String _evaluation = '';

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
      });
      
      AppLogger.info('메뉴 이미지 분석 시작...');
      AppLogger.info('건강 조건: ${widget.healthConditions.join(', ')}');
      
      if (widget.healthConditions.length > 5) {
        AppLogger.warning('주의: 건강 조건이 5개를 초과합니다. ${widget.healthConditions.length}개 조건');
      }
      
      final analysisResult = await _foodRepository.analyzeFood(
        widget.imageFile,
        widget.healthConditions,
      );
      
      AppLogger.info('분석 결과: 인식된 메뉴: ${analysisResult.recognizedFood}');
      AppLogger.info('분석 결과: 평가: ${analysisResult.evaluation}');
      AppLogger.info('분석 결과: 추천 개수: ${analysisResult.recommendations.length}');
      
      for (var rec in analysisResult.recommendations) {
        AppLogger.info('추천: ${rec.name}, 점수: ${rec.compatibilityScore}');
      }
      
      // 추천 결과가 없거나 모델이 적절하게 응답하지 않았을 때 기본 처리
      if (analysisResult.recommendations.isEmpty) {
        AppLogger.warning('추천 결과가 없습니다.');
        
        setState(() {
          _recommendations = []; // 빈 추천 목록 유지
          _recognizedFood = analysisResult.recognizedFood.isEmpty ? 
              "메뉴 분석 결과" : analysisResult.recognizedFood;
          _evaluation = analysisResult.evaluation.isEmpty ? 
              "이 메뉴에서 건강 상태에 적합한 음식을 찾을 수 없습니다." : analysisResult.evaluation;
          _isLoading = false;
        });
      } else {
        setState(() {
          _recommendations = analysisResult.recommendations;
          _recognizedFood = analysisResult.recognizedFood;
          _evaluation = analysisResult.evaluation;
          _isLoading = false;
        });
      }
    } catch (e) {
      AppLogger.error('메뉴 분석 오류', e);
      setState(() {
        _isLoading = false;
        _hasError = true;
        _errorMessage = '메뉴를 분석하는 중 오류가 발생했습니다: $e';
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
    final selectedRecs = _recommendations
        .where((rec) => _selectedFoodNames.contains(rec.name))
        .toList();
    if (selectedRecs.isEmpty) return null;
    final total = selectedRecs.fold<double>(
      0.0,
      (sum, rec) => sum + rec.compatibilityScore,
    );
    return (total / selectedRecs.length).clamp(0.0, 1.0);
  }

  Future<void> _showSaveMealSheet() async {
    if (_selectedFoodNames.isEmpty) {
      _showErrorDialog('저장할 음식을 한 개 이상 선택해주세요');
      return;
    }

    final avgScore = _calculateSelectedAverageScore();
    MealType selectedMealType = MealType.inferFromDateTime(DateTime.now());
    final memoController = TextEditingController();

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
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '식사 기록 저장',
                            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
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
                      _selectedFoodNames.join(', '),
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
                        hintText: '예: 국물은 남기고 건더기 위주로 먹음',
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

    if (result != null) {
      await _persistMeal(mealType: result.mealType, memo: result.memo);
    }
  }

  Future<void> _persistMeal({
    required MealType mealType,
    required String memo,
  }) async {
    AppLogger.info('식사 저장 시작 (${mealType.label})');

    try {
      setState(() {
        _isSaving = true;
      });

      if (!await widget.imageFile.exists()) {
        AppLogger.error('원본 이미지 파일이 존재하지 않음: ${widget.imageFile.path}');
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
        name: _selectedFoodNames.join(', '),
        description: _recommendations
            .where((rec) => _selectedFoodNames.contains(rec.name))
            .map((rec) => '${rec.name}: ${rec.description}')
            .join('\n\n'),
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
      setState(() {
        _isSaving = false;
      });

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
        setState(() {
          _isSaving = false;
        });
        _showErrorDialog('식사 정보를 저장하는 중 오류가 발생했습니다: $e');
      }
    }
  }

  void _viewMealHistory() {
    AppLogger.info('식사 기록 화면으로 이동');
    
    // 식사 저장 중이면 완료될 때까지 기다림
    if (_isLoading || _isSaving) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('식사 저장 중입니다. 잠시 기다려주세요.')),
      );
      return;
    }
    
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (BuildContext context) => const MealHistoryScreen(refreshOnShow: true),
      ),
    ).then((_) {
      AppLogger.info('식사 기록 화면에서 돌아옴');
    });
  }
  
  void _retryAnalysis() {
    _analyzeFood();
  }

  Future<void> _shareAnalysisPdf() async {
    if (_isSharingPdf || _isLoading || _hasError) return;
    setState(() => _isSharingPdf = true);

    try {
      final result = FoodAnalysisResult(
        recognizedFood: _recognizedFood,
        evaluation: _evaluation,
        recommendations: _recommendations,
      );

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
        subject: 'What Eat AI 음식 분석 결과',
        text: 'What Eat AI 맞춤 음식 분석 PDF 리포트입니다.',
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

  @override
  Widget build(BuildContext context) {
    final bool canSave =
        !_isLoading && !_hasError && _recommendations.isNotEmpty && _selectedFoodNames.isNotEmpty;
    final bool canSharePdf = !_isLoading && !_hasError;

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
            '분석 결과',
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
            if (canSave)
              IconButton(
                icon: const Icon(Icons.bookmark_add_rounded),
                onPressed: _isSaving ? null : _showSaveMealSheet,
                tooltip: '선택한 음식을 저장',
              ),
          ],
        ),
        body: Container(
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Color(0xFFE0F7FA), // Very light Cyan
                Color(0xFFF8F9FB), // Background default
              ],
              stops: [0.0, 0.4],
            ),
          ),
          child: SafeArea(
            bottom: false,
            child: _isLoading
                ? Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const CircularProgressIndicator(color: Color(0xFF00BFA5)),
                        const SizedBox(height: 16),
                        const Text('메뉴 이미지 분석 중...', style: TextStyle(fontSize: 16)),
                        const SizedBox(height: 24),
                        const GoogleBannerAd(),
                      ],
                    ),
                  )
                : _hasError
                    ? _buildErrorView()
                    : Column(
                        children: [
                          Expanded(child: _buildResultView()),
                          if (canSave) _buildBottomSaveBar(),
                        ],
                      ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomSaveBar() {
    final avgScore = _calculateSelectedAverageScore();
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
          onPressed: _isSaving ? null : _showSaveMealSheet,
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
          label: Text(
            _isSaving
                ? '저장 중...'
                : '선택한 ${_selectedFoodNames.length}개 식사 기록하기${avgScore != null ? ' (${(avgScore * 100).round()}%)' : ''}',
          ),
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
              Icons.error_outline,
              color: Colors.red,
              size: 64,
            ),
            const SizedBox(height: 16),
            Text(
              _errorMessage.isEmpty 
                  ? '메뉴를 분석하는 중 오류가 발생했습니다.' 
                  : _errorMessage.replaceAll('이미지', '메뉴').replaceAll('추천 음식', '메뉴 내 추천 음식'),
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 18),
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: _retryAnalysis,
              icon: const Icon(Icons.refresh),
              label: const Text('다시 분석하기'),
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.green,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 32,
                  vertical: 16,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
  
  Widget _buildResultView() {
    // 추천 음식 목록을 건강에 좋은 음식과 차선책으로 분리
    final goodFoods = _recommendations.where((rec) => !rec.name.toLowerCase().contains('차선책')).toList()
      ..sort((a, b) => b.compatibilityScore.compareTo(a.compatibilityScore));
    
    final alternativeFoods = _recommendations.where((rec) => rec.name.toLowerCase().contains('차선책')).toList()
      ..sort((a, b) => b.compatibilityScore.compareTo(a.compatibilityScore));
    
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 이미지 영역
          Container(
            height: 180,
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 12.0),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12.0),
              child: Image.file(
                widget.imageFile,
                fit: BoxFit.cover,
              ),
            ),
          ),
          
          // 분석 결과 영역
          Container(
            width: double.infinity,
            margin: const EdgeInsets.symmetric(horizontal: 16.0),
            padding: const EdgeInsets.all(24.0),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24.0),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 15,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '인식된 메뉴: $_recognizedFood',
                  style: const TextStyle(
                    fontSize: 18, 
                    fontWeight: FontWeight.bold
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _evaluation,
                  style: TextStyle(fontSize: 16, color: Colors.grey[700]),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 15),
                // --- AI 분석 결과 주의 문구 추가 --- 
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: Colors.orange.shade50, // 눈에 띄는 배경색
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.orange.shade200, width: 1), // 테두리 추가
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Colors.orange.shade700, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '중요 안내: 본 분석 결과는 AI가 생성한 일반적인 정보이며 참고용입니다. 앱 내 정보는 의학적 진단이나 전문가의 조언을 대체할 수 없으며, 인용된 출처 정보가 없거나 부정확할 수 있습니다. 건강 관련 결정은 반드시 의사 또는 자격을 갖춘 의료 전문가와 상의하십시오.',
                          style: TextStyle(
                            fontSize: 13.5, // 약간 작은 폰트
                            color: Colors.orange.shade900, // 좀 더 진한 텍스트 색상
                            height: 1.4, // 줄 간격
                            fontWeight: FontWeight.w500, // 약간 두껍게
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                // --- 주의 문구 끝 --- 
                const SizedBox(height: 20),
                const Divider(),
                Text(
                  '고려된 건강 조건: ${widget.healthConditions.join(", ")}',
                  style: const TextStyle(fontSize: 14, color: Colors.grey),
                ),
              ],
            ),
          ),
          
          // 첫 번째 Google AdMob 배너 광고 추가
          const GoogleBannerAd(),
          
          // 다시 분석 버튼 (모든 추천이 없을 때)
          if (_recommendations.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24.0),
              child: Column(
                children: [
                  // 추천 음식 제목
                  Text(
                    '추천 결과',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Colors.green.shade800,
                      fontWeight: FontWeight.bold,
                      shadows: [
                        Shadow(
                          color: Colors.white,
                          offset: Offset(0, 0),
                          blurRadius: 3,
                        ),
                      ],
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 24),
                  const Text(
                    '이 메뉴에서 건강 상태에 적합한 음식을 찾을 수 없습니다.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '다른 메뉴를 다시 시도해보세요.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 15),
                  ),
                  const SizedBox(height: 24),
                  ElevatedButton.icon(
                    onPressed: _retryAnalysis,
                    icon: const Icon(Icons.refresh),
                    label: const Text('다시 분석하기'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.green.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                    ),
                  ),
                ],
              ),
            ),
          
          // 건강에 좋은 음식 섹션
          if (goodFoods.isNotEmpty) ...[
            // 건강에 좋은 음식 제목
            Container(
              width: double.infinity,
              padding: const EdgeInsets.only(top: 24.0, left: 16.0, right: 16.0, bottom: 8.0),
              child: Text(
                '이 메뉴에서 건강에 좋은 음식 순위',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: const Color(0xFF00897B),
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            
            // 건강에 좋은 음식 목록
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 16.0, left: 16.0, right: 16.0),
              itemCount: goodFoods.length,
              itemBuilder: (BuildContext context, int index) {
                return _buildRecommendationCard(goodFoods[index], false);
              },
            ),
          ],
          
          // 두 번째 Google AdMob 배너 광고 추가 (좀 더 큰 사이즈)
          const GoogleBannerAd(adType: 'large'),
          
          // 차선책 음식 섹션
          if (alternativeFoods.isNotEmpty) ...[
            // 차선책 음식 제목
            Container(
              width: double.infinity,
              padding: const EdgeInsets.only(top: 32.0, left: 16.0, right: 16.0, bottom: 8.0),
              child: Text(
                '조금 더 나은 차선책 옵션',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: const Color(0xFFE57373),
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            
            // 차선책 음식 목록
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 24.0, left: 16.0, right: 16.0),
              itemCount: alternativeFoods.length,
              itemBuilder: (BuildContext context, int index) {
                return _buildRecommendationCard(alternativeFoods[index], true);
              },
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRecommendationCard(FoodRecommendation recommendation, bool isAlternative) {
    // 트렌디한 색상 적용
    final Color backgroundColor = isAlternative 
        ? const Color(0xFFFFF0EC)  // Soft red/orange
        : const Color(0xFFE0F2F1); // Soft teal
    
    final Color borderColor = isAlternative
        ? const Color(0xFFFFCCBC)
        : const Color(0xFFB2DFDB);
    
    final Color iconColor = isAlternative
        ? const Color(0xFFE57373)
        : const Color(0xFF00BFA5);
    
    final Widget icon = isAlternative
        ? const Icon(Icons.change_circle_outlined, size: 24)
        : const Icon(Icons.check_circle_rounded, size: 24);
    
    final bool isSelected = _selectedFoodNames.contains(recommendation.name);
    
    // 적합도 점수 정수 변환 (0-100 척도)
    final int compatibilityPercentage = (recommendation.compatibilityScore * 100).round();
    
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: isSelected ? const Color(0xFF00897B) : borderColor,
          width: isSelected ? 2.5 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: isSelected ? const Color(0xFF00897B).withOpacity(0.15) : Colors.black.withOpacity(0.03),
            blurRadius: isSelected ? 15 : 8,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: InkWell(
        onTap: () => _toggleFoodSelection(recommendation.name),
        borderRadius: BorderRadius.circular(20),
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 헤더 영역 (음식 이름 + 아이콘)
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Text(
                      recommendation.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    child: CircleAvatar(
                      backgroundColor: backgroundColor,
                      child: IconTheme(
                        data: IconThemeData(color: iconColor),
                        child: isSelected
                            ? const Icon(Icons.check, size: 24, color: Colors.blue)
                            : icon,
                      ),
                    ),
                  ),
                ],
              ),
              
              const SizedBox(height: 12),
              
              // 적합도 표시 바
              Row(
                children: [
                  Icon(
                    Icons.favorite,
                    color: compatibilityPercentage >= 80
                        ? Colors.green
                        : compatibilityPercentage >= 60
                            ? Colors.amber
                            : Colors.orange,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '적합도: $compatibilityPercentage%',
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                ],
              ),
              
              const SizedBox(height: 8),
              
              // 적합도 그라데이션 바 추가
              Container(
                height: 12,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(6),
                  gradient: const LinearGradient(
                    colors: [Colors.red, Colors.yellow, Colors.green],
                    stops: [0.0, 0.5, 1.0],
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Stack(
                    children: [
                      Container(
                        width: double.infinity,
                        color: Colors.grey.shade200,
                      ),
                      FractionallySizedBox(
                        widthFactor: recommendation.compatibilityScore,
                        child: Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                Colors.red,
                                Colors.orange,
                                Colors.yellow,
                                Colors.lightGreen,
                                Colors.green,
                              ],
                              stops: const [0.0, 0.25, 0.5, 0.75, 1.0],
                            ),
                          ),
                        ),
                      ),
                      // 점수 마커
                      Positioned(
                        left: MediaQuery.of(context).size.width * 0.9 * recommendation.compatibilityScore - 16,
                        child: Container(
                          width: 4,
                          height: 12,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              
              const SizedBox(height: 8),
              
              // 설명
              Text(
                recommendation.description,
                style: const TextStyle(fontSize: 14),
              ),
              
              // 출처 정보 표시 (새로운 _buildSourceWidget 사용)
              if (recommendation.source.isNotEmpty)
                _buildSourceWidget(recommendation.source),
              
              // 선택 상태 표시
              if (isSelected)
                Padding(
                  padding: const EdgeInsets.only(top: 8.0),
                  child: Row(
                    children: [
                      Icon(Icons.check_circle, color: Colors.blue.shade500, size: 20),
                      const SizedBox(width: 4),
                      const Text(
                        '선택됨',
                        style: TextStyle(
                          color: Colors.blue,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  // 새로운 출처 표시 위젯
  Widget _buildSourceWidget(String sourceText) {
    // 현재 앱 언어 코드 가져오기
    final String langCode = ui.PlatformDispatcher.instance.locale.languageCode;

    // 다국어 문자열 정의
    final String noSourceText = langCode == 'ko' ? '출처 정보 없음' : 'Source information not available';
    final String generalSourceBaseText = langCode == 'ko' ? '일반적인 식단 지침 보기 (AHA)' : 'View general dietary guidelines (AHA)';
    final String specificSourceBaseText = langCode == 'ko' ? '출처 링크' : 'Source link';
    final String noSourceLinkText = langCode == 'ko' ? '(출처 링크 없음)' : '(Source link not available)';

    // 일반적인 출처 정보 (Fallback 용)
    const String generalSourceUrl = 'https://www.heart.org/en/healthy-living/healthy-eating/eat-smart/nutrition-basics/aha-dietary-recommendations';

    // 초기 유효성 검사: 비어있거나 "출처 정보 없음" 키워드 포함 시
    if (sourceText.trim().isEmpty || sourceText.contains('출처 정보 없음')) {
      // "출처 정보 없음" 텍스트 표시 (스타일은 유지)
      return Padding(
        padding: const EdgeInsets.only(top: 8.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.source_outlined, size: 16, color: Colors.grey),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                noSourceText, // 다국어 텍스트 적용
                style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.orange),
              ),
            ),
          ],
        ),
      );
    }

    // URL 패턴으로 URL 추출 시도
    final urlPattern = r'^(https?:\/\/)?([\w\-]+\.)+[\w\-]+(\/[\w\-./?%&=]*)?$';
    final regex = RegExp(urlPattern);
    final isUrlOnly = regex.hasMatch(sourceText.trim());
    String? specificUrl;
    String summary = sourceText; // 기본값
    bool useGeneralSource = false;

    if (isUrlOnly) {
      specificUrl = sourceText.trim();
      summary = specificSourceBaseText; // URL만 있을 때 기본 텍스트 (다국어 적용)
    } else {
      final urlMatch = RegExp(r'\(URL:\s*(https?://[^\)]+)\)').firstMatch(sourceText);
      if (urlMatch != null) {
        specificUrl = urlMatch.group(1);
        summary = sourceText.substring(0, urlMatch.start).trim();
      } else {
        if (!regex.hasMatch(sourceText.trim())) {
          useGeneralSource = true;
        }
        summary = sourceText;
        useGeneralSource = true;
      }
    }

    // 최종적으로 표시할 위젯 결정
    if (useGeneralSource || specificUrl == null) {
       // 요약 텍스트와 함께 일반 링크 표시
      String displaySummary = summary.isNotEmpty ? "$summary ($generalSourceBaseText)" : generalSourceBaseText;
      return _buildGeneralSourceLink(displaySummary, generalSourceUrl);
    } else {
      // 특정 요약/텍스트와 추출된 특정 URL 링크 표시
      return Padding(
        padding: const EdgeInsets.only(top: 8.0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.source_outlined, size: 16, color: Colors.grey),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(summary.isNotEmpty ? summary : specificSourceBaseText, // 다국어 적용
                       style: const TextStyle(fontSize: 12, fontStyle: FontStyle.italic, color: Colors.grey)),
                  GestureDetector(
                    onTap: () => _launchUrl(specificUrl!, context),
                    child: Text(
                      specificUrl,
                      style: const TextStyle(fontSize: 12, color: Colors.blue, decoration: TextDecoration.underline),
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
  }

  // 일반 출처 링크 위젯 생성 헬퍼
  Widget _buildGeneralSourceLink(String text, String url) {
    return Padding(
      padding: const EdgeInsets.only(top: 8.0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.source_outlined, size: 16, color: Colors.grey),
          const SizedBox(width: 6),
          Expanded(
            child: GestureDetector(
               onTap: () => _launchUrl(url, context), // _launchUrl 헬퍼 함수 사용
               child: Text(
                 text,
                 style: const TextStyle(fontSize: 12, color: Colors.blue, decoration: TextDecoration.underline),
               ),
            ),
          ),
        ],
      ),
    );
  }

  // URL 실행 로직 헬퍼 함수 (오류 처리 포함)
  Future<void> _launchUrl(String urlString, BuildContext context) async {
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    Uri? uri = Uri.tryParse(urlString);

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
          AppLogger.warning('Could not launch $urlString');
          scaffoldMessenger.showSnackBar(
            SnackBar(content: Text('링크를 열 수 없습니다: $urlString')),
          );
        }
      } else {
        AppLogger.warning('Could not launch $urlString');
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

  void _toggleFoodSelection(String foodName) {
    setState(() {
      if (_selectedFoodNames.contains(foodName)) {
        _selectedFoodNames.remove(foodName);
      } else {
        _selectedFoodNames.add(foodName);
      }
    });
  }
}