import 'dart:io';
import 'dart:ui' as ui;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import '../models/diet_summary.dart';
import '../models/meal.dart';
import '../repositories/food_repository.dart';
import '../services/diet_pdf_service.dart';
import '../services/meal_backup_service.dart';
import '../theme/app_theme.dart';
import '../utils/logger.dart';
import '../utils/meal_image_storage.dart';
import '../utils/share_helper.dart';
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
  BackupReminderStatus? _backupReminder;
  bool _isLoading = true;
  bool _isBusyAction = false;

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
      final reminder = await MealBackupService.getBackupReminderStatus(meals);

      if (mounted) {
        setState(() {
          _meals = meals;
          _documentsDirPath = docsDir;
          _backupReminder = reminder;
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

  Future<T?> _runWithProgressDialog<T>(
    String message,
    Future<T> Function() action,
  ) async {
    if (_isBusyAction) return null;
    setState(() => _isBusyAction = true);

    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          content: Row(
            children: [
              const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      return await action();
    } finally {
      if (mounted) {
        Navigator.of(context, rootNavigator: true).pop();
        setState(() => _isBusyAction = false);
      }
    }
  }

  Future<void> _showBackupRestoreSheet() async {
    final lastBackupAt = await MealBackupService.getLastBackupAt();
    if (!mounted) return;

    final lastBackupLabel = lastBackupAt != null
        ? '마지막 백업: ${DateFormat('yyyy.MM.dd HH:mm').format(lastBackupAt)}'
        : '아직 백업한 기록이 없습니다';

    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          padding: EdgeInsets.fromLTRB(
            24,
            16,
            24,
            24 + MediaQuery.of(sheetContext).padding.bottom,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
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
                '식사 기록 백업 및 복원',
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                '$lastBackupLabel · 현재 기록 ${_meals.length}건',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade600,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 20),
              _buildSheetActionTile(
                icon: Icons.upload_file_rounded,
                iconBgColor: const Color(0xFFE0F2F1),
                iconColor: AppColors.secondary,
                title: '백업 파일 저장 (.zip)',
                subtitle: '모든 식사 기록과 사진을 ZIP으로 묶어 iCloud Drive·파일 앱 등에 저장합니다',
                enabled: _meals.isNotEmpty,
                onTap: () => Navigator.pop(sheetContext, 'export'),
              ),
              const SizedBox(height: 12),
              _buildSheetActionTile(
                icon: Icons.download_for_offline_rounded,
                iconBgColor: const Color(0xFFE8F5E9),
                iconColor: const Color(0xFF2E7D32),
                title: '백업 파일에서 복원 (.zip)',
                subtitle: '기존 기록은 유지하고 중복 없이 새 기록과 사진만 안전하게 복원합니다',
                enabled: true,
                onTap: () => Navigator.pop(sheetContext, 'restore'),
              ),
            ],
          ),
        );
      },
    );

    if (action == 'export') {
      await _exportBackupZip();
    } else if (action == 'restore') {
      await _restoreFromBackupZip();
    }
  }

  Widget _buildSheetActionTile({
    required IconData icon,
    required Color iconBgColor,
    required Color iconColor,
    required String title,
    required String subtitle,
    required bool enabled,
    required VoidCallback onTap,
  }) {
    return Material(
      color: enabled ? AppColors.background : Colors.grey.shade100,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: enabled ? iconBgColor : Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  icon,
                  color: enabled ? iconColor : Colors.grey.shade400,
                  size: 24,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: enabled
                            ? AppColors.textPrimary
                            : Colors.grey.shade500,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: enabled
                            ? Colors.grey.shade600
                            : Colors.grey.shade400,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                color: enabled ? Colors.grey.shade500 : Colors.grey.shade300,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _exportBackupZip() async {
    if (_meals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('백업할 식사 기록이 없습니다')),
      );
      return;
    }

    try {
      final exportResult = await _runWithProgressDialog(
        '식사 기록과 사진을 백업 파일로 압축하고 있습니다...',
        () => MealBackupService.exportBackupZipFile(
          _meals,
          documentsDirPath: _documentsDirPath,
        ),
      );
      if (exportResult == null || !mounted) return;

      final dateLabel = DateFormat('yyyy.MM.dd').format(DateTime.now());
      final shareResult = await shareFileWithOrigin(
        context,
        file: exportResult.file,
        mimeType: 'application/zip',
        subject: 'What Eat 식단 백업 ($dateLabel)',
        text: 'What Eat 식사 기록 ${exportResult.mealCount}건(사진 ${exportResult.imageCount}장) 백업 파일입니다.',
      );

      if (shareResult.status != ShareResultStatus.dismissed) {
        await MealBackupService.markBackupCompleted(
          mealCount: exportResult.mealCount,
        );
        final updatedReminder =
            await MealBackupService.getBackupReminderStatus(_meals);
        if (!mounted) return;
        setState(() {
          _backupReminder = updatedReminder;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '백업 완료: 식사 ${exportResult.mealCount}건, 사진 ${exportResult.imageCount}장',
            ),
          ),
        );
      }
    } catch (e, stack) {
      AppLogger.error('백업 ZIP 생성/공유 오류', e, stack);
      if (mounted) {
        _showErrorDialog('백업 파일을 만드는 중 오류가 발생했습니다: $e');
      }
    }
  }

  Future<void> _restoreFromBackupZip() async {
    try {
      final picked = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['zip'],
        withData: true,
      );
      if (picked == null || picked.files.isEmpty) return;

      final selectedFile = picked.files.single;
      Uint8List? zipBytes = selectedFile.bytes;
      if (zipBytes == null && selectedFile.path != null) {
        zipBytes = await File(selectedFile.path!).readAsBytes();
      }
      if (zipBytes == null || zipBytes.isEmpty) {
        if (mounted) {
          _showErrorDialog('선택한 백업 파일을 읽을 수 없습니다.');
        }
        return;
      }

      final docsDir =
          _documentsDirPath ?? await MealImageStorage.getDocumentsDirPath();

      final restoreResult = await _runWithProgressDialog(
        '백업 파일에서 식사 기록과 사진을 복원하고 있습니다...',
        () => MealBackupService.restoreFromBackupZipBytes(
          zipBytes!,
          existingMeals: _meals,
          documentsDirPath: docsDir,
          insertMeal: _foodRepository.saveMeal,
        ),
      );
      if (restoreResult == null || !mounted) return;

      await _loadMealHistory();
      if (!mounted) return;

      showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
          ),
          title: const Text('백업 복원 완료'),
          content: Text(
            '총 ${restoreResult.totalInBackupCount}건 중\n'
            '• 새로 복원된 식사: ${restoreResult.restoredMealsCount}건\n'
            '• 복원된 사진: ${restoreResult.restoredImagesCount}장\n'
            '• 중복으로 건너뜀: ${restoreResult.skippedDuplicatesCount}건',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('확인'),
            ),
          ],
        ),
      );
    } on FormatException catch (e) {
      if (mounted) {
        _showErrorDialog(e.message);
      }
    } catch (e, stack) {
      AppLogger.error('백업 복원 오류', e, stack);
      if (mounted) {
        _showErrorDialog('백업 파일을 복원하는 중 오류가 발생했습니다: $e');
      }
    }
  }

  Future<void> _dismissBackupReminder() async {
    await MealBackupService.dismissBackupReminder();
    if (!mounted) return;
    setState(() {
      _backupReminder = null;
    });
  }

  Future<void> _showPdfReportSheet() async {
    if (_meals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('공유할 식사 기록이 없습니다')),
      );
      return;
    }

    final now = DateTime.now();
    final selectedPeriod = await showModalBottomSheet<DietReportPeriod>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          padding: EdgeInsets.fromLTRB(
            24,
            16,
            24,
            24 + MediaQuery.of(sheetContext).padding.bottom,
          ),
          decoration: const BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
          ),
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
                'PDF 식단 리포트 공유',
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
              ),
              const SizedBox(height: 6),
              Text(
                '리포트에 포함할 기간을 선택하면 사진과 영양 분석이 담긴 PDF를 생성합니다',
                style: TextStyle(
                  fontSize: 13,
                  color: Colors.grey.shade600,
                ),
              ),
              const SizedBox(height: 18),
              ...DietReportPeriod.values.map((period) {
                final count = DietPdfService.filterMealsForPeriod(
                  _meals,
                  period,
                  now: now,
                ).length;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: _buildSheetActionTile(
                    icon: Icons.picture_as_pdf_rounded,
                    iconBgColor: const Color(0xFFFFEBEE),
                    iconColor: const Color(0xFFC62828),
                    title: '${period.label} 리포트 ($count건)',
                    subtitle: count > 0
                        ? '요약 통계, 끼니별 분포, 사진 포함 식사 내역 PDF'
                        : '해당 기간에 기록된 식사가 없습니다',
                    enabled: count > 0,
                    onTap: () => Navigator.pop(sheetContext, period),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );

    if (selectedPeriod != null) {
      await _sharePeriodReportPdf(selectedPeriod);
    }
  }

  Future<void> _sharePeriodReportPdf(DietReportPeriod period) async {
    final targetMeals = DietPdfService.filterMealsForPeriod(_meals, period);
    if (targetMeals.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${period.label}에 기록된 식사가 없습니다')),
      );
      return;
    }

    try {
      final docsDir =
          _documentsDirPath ?? await MealImageStorage.getDocumentsDirPath();

      final pdfFile = await _runWithProgressDialog(
        '${period.label} PDF 식단 리포트를 만들고 있습니다...',
        () async {
          final bytes = await DietPdfService.generatePeriodReportPdf(
            meals: targetMeals,
            periodLabel: period.label,
            documentsDirPath: docsDir,
          );
          return DietPdfService.savePdfToTempFile(
            bytes,
            filePrefix: 'whateat_report',
          );
        },
      );
      if (pdfFile == null || !mounted) return;

      await shareFileWithOrigin(
        context,
        file: pdfFile,
        mimeType: 'application/pdf',
        subject: 'What Eat 식단 리포트 (${period.label})',
        text: 'What Eat ${period.label} 식단 리포트 (총 ${targetMeals.length}건)입니다.',
      );
    } catch (e, stack) {
      AppLogger.error('기간 PDF 리포트 생성/공유 오류', e, stack);
      if (mounted) {
        _showErrorDialog('PDF 리포트를 생성하는 중 오류가 발생했습니다: $e');
      }
    }
  }

  Future<void> _shareSingleMealPdf(Meal meal) async {
    try {
      final docsDir =
          _documentsDirPath ?? await MealImageStorage.getDocumentsDirPath();

      final pdfFile = await _runWithProgressDialog(
        '식사 기록 PDF를 만들고 있습니다...',
        () async {
          final bytes = await DietPdfService.generateSingleMealPdf(
            meal: meal,
            documentsDirPath: docsDir,
          );
          return DietPdfService.savePdfToTempFile(
            bytes,
            filePrefix: 'whateat_meal',
          );
        },
      );
      if (pdfFile == null || !mounted) return;

      await shareFileWithOrigin(
        context,
        file: pdfFile,
        mimeType: 'application/pdf',
        subject: 'What Eat 식사 기록 - ${meal.name}',
        text:
            '${DateFormat('yyyy.MM.dd HH:mm').format(meal.date)} ${meal.mealType.label} · ${meal.name}',
      );
    } catch (e, stack) {
      AppLogger.error('단일 식사 PDF 공유 오류', e, stack);
      if (mounted) {
        _showErrorDialog('식사 기록 PDF를 생성하는 중 오류가 발생했습니다: $e');
      }
    }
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
          actions: [
            if (_meals.isNotEmpty)
              IconButton(
                icon: const Icon(Icons.picture_as_pdf_rounded),
                onPressed: _isBusyAction ? null : _showPdfReportSheet,
                tooltip: 'PDF 리포트 공유',
              ),
            IconButton(
              icon: const Icon(Icons.folder_zip_outlined),
              onPressed: _isBusyAction ? null : _showBackupRestoreSheet,
              tooltip: '백업 및 복원',
            ),
          ],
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
                              if (_backupReminder?.shouldRemind == true) ...[
                                _buildBackupReminderBanner(_backupReminder!),
                                const SizedBox(height: 14),
                              ],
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

  Widget _buildBackupReminderBanner(BackupReminderStatus reminder) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFFFBEB),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF3C7),
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.backup_rounded,
              color: Color(0xFFB45309),
              size: 20,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '백업을 권장해요',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF92400E),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  reminder.message,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: Color(0xFF78350F),
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _isBusyAction ? null : _exportBackupZip,
                  style: TextButton.styleFrom(
                    backgroundColor: const Color(0xFFD97706),
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.upload_file_rounded, size: 15),
                  label: const Text(
                    '지금 백업하기',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: _dismissBackupReminder,
            icon: const Icon(
              Icons.close_rounded,
              size: 18,
              color: Color(0xFFB45309),
            ),
            padding: const EdgeInsets.all(4),
            constraints: const BoxConstraints(),
            tooltip: '나중에 하기',
          ),
        ],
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
                const SizedBox(height: 20),
                OutlinedButton.icon(
                  onPressed: _isBusyAction ? null : _restoreFromBackupZip,
                  icon: const Icon(Icons.download_for_offline_rounded, size: 18),
                  label: const Text('백업 파일(.zip)에서 복원하기'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.secondary,
                    side: const BorderSide(color: AppColors.primary),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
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
                        Icons.ios_share_rounded,
                        color: AppColors.primary,
                        size: 20,
                      ),
                      onPressed:
                          _isBusyAction ? null : () => _shareSingleMealPdf(meal),
                      tooltip: 'PDF로 공유',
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