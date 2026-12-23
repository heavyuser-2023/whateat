import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../models/food_analysis_result.dart';
import '../models/meal.dart';
import '../utils/logger.dart';
import '../utils/meal_image_storage.dart';

enum DietReportPeriod {
  last7Days('최근 7일', 7),
  last30Days('최근 30일', 30),
  all('전체 기록', null);

  final String label;
  final int? days;

  const DietReportPeriod(this.label, this.days);
}

/// Generates offline Korean-supported PDF reports for diet history periods,
/// individual meal logs, and live AI food analysis results.
class DietPdfService {
  static const String regularFontAssetPath = 'assets/fonts/NanumSquareR.ttf';
  static const String boldFontAssetPath = 'assets/fonts/NanumSquareB.ttf';
  static const List<String> _koreanWeekdays = ['월', '화', '수', '목', '금', '토', '일'];

  static const PdfColor _primaryColor = PdfColor.fromInt(0xFF00897B);
  static const PdfColor _accentColor = PdfColor.fromInt(0xFF00BFA5);
  static const PdfColor _softTintColor = PdfColor.fromInt(0xFFF0FDF8);
  static const PdfColor _surfaceGray = PdfColor.fromInt(0xFFF8FAFC);
  static const PdfColor _borderColor = PdfColor.fromInt(0xFFE2E8F0);
  static const PdfColor _textPrimary = PdfColor.fromInt(0xFF1F2937);
  static const PdfColor _textSecondary = PdfColor.fromInt(0xFF6B7280);
  static const PdfColor _amberColor = PdfColor.fromInt(0xFFD97706);
  static const PdfColor _dangerColor = PdfColor.fromInt(0xFFDC2626);

  static const String _medicalDisclaimer =
      '※ 본 리포트는 AI 분석 기반 식단 기록 요약이며 의학적 진단이나 처방을 대체하지 않습니다.';

  static pw.Font? _cachedRegularFont;
  static pw.Font? _cachedBoldFont;

  /// Filters [meals] for the selected [period] and returns them sorted newest-first.
  static List<Meal> filterMealsForPeriod(
    List<Meal> meals,
    DietReportPeriod period, {
    DateTime? now,
  }) {
    final reference = now ?? DateTime.now();
    final List<Meal> filtered;
    if (period.days == null) {
      filtered = List<Meal>.from(meals);
    } else {
      final todayStart = DateTime(reference.year, reference.month, reference.day);
      final windowStart = todayStart.subtract(Duration(days: period.days! - 1));
      final windowEndExclusive = todayStart.add(const Duration(days: 1));
      filtered = meals
          .where((meal) =>
              !meal.date.isBefore(windowStart) &&
              meal.date.isBefore(windowEndExclusive))
          .toList();
    }
    filtered.sort((a, b) => b.date.compareTo(a.date));
    return filtered;
  }

  /// Generates a multi-page Korean PDF report summarizing all [meals] in [periodLabel].
  static Future<Uint8List> generatePeriodReportPdf({
    required List<Meal> meals,
    required String periodLabel,
    required String documentsDirPath,
    Uint8List? regularFontBytes,
    Uint8List? boldFontBytes,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    final fonts = await _resolveFonts(
      regularFontBytes: regularFontBytes,
      boldFontBytes: boldFontBytes,
    );

    final sortedMeals = List<Meal>.from(meals)
      ..sort((a, b) => b.date.compareTo(a.date));

    final stats = _computePeriodStats(sortedMeals);

    final pdf = pw.Document(
      title: 'What Eat 식단 리포트 ($periodLabel)',
      author: 'What Eat',
      theme: pw.ThemeData.withFont(
        base: fonts.regular,
        bold: fonts.bold,
      ),
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 36),
        header: (context) => context.pageNumber == 1
            ? pw.SizedBox.shrink()
            : _buildContinuationHeader('What Eat 식단 리포트 · $periodLabel'),
        footer: (context) => _buildFooter(context),
        build: (context) {
          final widgets = <pw.Widget>[
            _buildReportBanner(
              title: 'What Eat 식단 리포트',
              subtitle: '맞춤형 건강 식단 기록 요약',
              badgeText: periodLabel,
              generatedAt: timestamp,
            ),
            pw.SizedBox(height: 14),
            _buildPeriodSummarySection(stats),
            pw.SizedBox(height: 16),
            _buildSectionHeading('식사 기록 상세 (${sortedMeals.length}건)'),
            pw.SizedBox(height: 8),
          ];

          if (sortedMeals.isEmpty) {
            widgets.add(
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(24),
                decoration: pw.BoxDecoration(
                  color: _surfaceGray,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: _borderColor),
                ),
                child: pw.Center(
                  child: pw.Text(
                    '선택한 기간에 기록된 식사가 없습니다.',
                    style: const pw.TextStyle(
                      fontSize: 11,
                      color: _textSecondary,
                    ),
                  ),
                ),
              ),
            );
          } else {
            for (final meal in sortedMeals) {
              final image = _tryLoadMealMemoryImage(
                meal,
                documentsDirPath: documentsDirPath,
              );
              widgets.add(_buildMealRecordCard(meal, image: image));
              widgets.add(pw.SizedBox(height: 10));
            }
          }

          return widgets;
        },
      ),
    );

    return Uint8List.fromList(await pdf.save());
  }

  /// Generates a clean PDF card for a single saved [meal] record.
  static Future<Uint8List> generateSingleMealPdf({
    required Meal meal,
    required String documentsDirPath,
    Uint8List? regularFontBytes,
    Uint8List? boldFontBytes,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    final fonts = await _resolveFonts(
      regularFontBytes: regularFontBytes,
      boldFontBytes: boldFontBytes,
    );
    final image = _tryLoadMealMemoryImage(
      meal,
      documentsDirPath: documentsDirPath,
    );

    final pdf = pw.Document(
      title: 'What Eat 식사 기록 - ${meal.name}',
      author: 'What Eat',
      theme: pw.ThemeData.withFont(
        base: fonts.regular,
        bold: fonts.bold,
      ),
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 36),
        footer: (context) => _buildFooter(context),
        build: (context) => [
          _buildReportBanner(
            title: 'What Eat 식사 기록',
            subtitle: _formatKoreanDateTime(meal.date),
            badgeText: meal.mealType.label,
            generatedAt: timestamp,
          ),
          pw.SizedBox(height: 16),
          if (image != null) ...[
            pw.Container(
              width: double.infinity,
              height: 210,
              decoration: pw.BoxDecoration(
                color: _surfaceGray,
                borderRadius: pw.BorderRadius.circular(12),
                border: pw.Border.all(color: _borderColor),
              ),
              child: pw.ClipRRect(
                horizontalRadius: 12,
                verticalRadius: 12,
                child: pw.Image(image, fit: pw.BoxFit.cover),
              ),
            ),
            pw.SizedBox(height: 16),
          ],
          pw.Container(
            width: double.infinity,
            padding: const pw.EdgeInsets.all(16),
            decoration: pw.BoxDecoration(
              color: PdfColors.white,
              borderRadius: pw.BorderRadius.circular(12),
              border: pw.Border.all(color: _borderColor),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Expanded(
                      child: pw.Text(
                        meal.name,
                        style: pw.TextStyle(
                          fontSize: 16,
                          fontWeight: pw.FontWeight.bold,
                          color: _textPrimary,
                        ),
                      ),
                    ),
                    if (meal.compatibilityScore != null) ...[
                      pw.SizedBox(width: 8),
                      _buildScoreBadge(meal.compatibilityScore!),
                    ],
                  ],
                ),
                if (meal.healthConditions.isNotEmpty) ...[
                  pw.SizedBox(height: 10),
                  _buildTagWrap(meal.healthConditions),
                ],
                if (meal.memo.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 12),
                  pw.Container(
                    width: double.infinity,
                    padding: const pw.EdgeInsets.all(10),
                    decoration: pw.BoxDecoration(
                      color: _softTintColor,
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(
                        color: const PdfColor.fromInt(0xFFB2DFDB),
                      ),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          '내 메모',
                          style: pw.TextStyle(
                            fontSize: 9,
                            fontWeight: pw.FontWeight.bold,
                            color: _primaryColor,
                          ),
                        ),
                        pw.SizedBox(height: 3),
                        pw.Text(
                          meal.memo.trim(),
                          style: const pw.TextStyle(
                            fontSize: 10,
                            color: _textPrimary,
                            lineSpacing: 3,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (meal.description.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 14),
                  pw.Text(
                    'AI 영양 분석 요약',
                    style: pw.TextStyle(
                      fontSize: 10,
                      fontWeight: pw.FontWeight.bold,
                      color: _textSecondary,
                    ),
                  ),
                  pw.SizedBox(height: 6),
                  pw.Text(
                    meal.description.trim(),
                    style: const pw.TextStyle(
                      fontSize: 10,
                      color: _textPrimary,
                      lineSpacing: 3.5,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );

    return Uint8List.fromList(await pdf.save());
  }

  /// Generates a shareable PDF report from a live [FoodAnalysisResult].
  static Future<Uint8List> generateAnalysisResultPdf({
    required FoodAnalysisResult analysisResult,
    required List<String> healthConditions,
    File? imageFile,
    Uint8List? imageBytes,
    Set<String>? selectedFoodNames,
    Uint8List? regularFontBytes,
    Uint8List? boldFontBytes,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    final fonts = await _resolveFonts(
      regularFontBytes: regularFontBytes,
      boldFontBytes: boldFontBytes,
    );

    Uint8List? resolvedBytes = imageBytes;
    if (resolvedBytes == null && imageFile != null && imageFile.existsSync()) {
      try {
        resolvedBytes = imageFile.readAsBytesSync();
      } catch (e) {
        AppLogger.warning('분석 결과 PDF 이미지 읽기 실패: $e');
      }
    }
    final image = _safeMemoryImage(resolvedBytes);
    final selected = selectedFoodNames ?? const <String>{};

    final pdf = pw.Document(
      title: 'What Eat AI 음식 분석 리포트',
      author: 'What Eat',
      theme: pw.ThemeData.withFont(
        base: fonts.regular,
        bold: fonts.bold,
      ),
    );

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.fromLTRB(32, 32, 32, 36),
        header: (context) => context.pageNumber == 1
            ? pw.SizedBox.shrink()
            : _buildContinuationHeader('What Eat AI 음식 분석 리포트'),
        footer: (context) => _buildFooter(context),
        build: (context) {
          final trafficColor = _trafficPdfColor(analysisResult.trafficLight);
          final headlineText = analysisResult.headline.trim().isNotEmpty
              ? analysisResult.headline.trim()
              : analysisResult.trafficLight.defaultSubtitle;

          final widgets = <pw.Widget>[
            _buildReportBanner(
              title: 'What Eat AI 식단 신호등 리포트',
              subtitle:
                  '${analysisResult.photoType.badgeLabel} · ${analysisResult.trafficLight.label}',
              badgeText: analysisResult.trafficLight.label,
              generatedAt: timestamp,
            ),
            pw.SizedBox(height: 14),
            pw.Container(
              padding: const pw.EdgeInsets.all(14),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                borderRadius: pw.BorderRadius.circular(10),
                border: pw.Border.all(color: trafficColor, width: 1.1),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  if (image != null) ...[
                    pw.Container(
                      width: 110,
                      height: 110,
                      decoration: pw.BoxDecoration(
                        color: _surfaceGray,
                        borderRadius: pw.BorderRadius.circular(8),
                        border: pw.Border.all(color: _borderColor),
                      ),
                      child: pw.ClipRRect(
                        horizontalRadius: 8,
                        verticalRadius: 8,
                        child: pw.Image(image, fit: pw.BoxFit.cover),
                      ),
                    ),
                    pw.SizedBox(width: 14),
                  ],
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Row(
                          children: [
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: pw.BoxDecoration(
                                color: trafficColor,
                                borderRadius: pw.BorderRadius.circular(8),
                              ),
                              child: pw.Text(
                                analysisResult.trafficLight.label,
                                style: pw.TextStyle(
                                  fontSize: 8.5,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.white,
                                ),
                              ),
                            ),
                            pw.SizedBox(width: 6),
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: pw.BoxDecoration(
                                color: _surfaceGray,
                                borderRadius: pw.BorderRadius.circular(8),
                                border: pw.Border.all(color: _borderColor),
                              ),
                              child: pw.Text(
                                analysisResult.photoType.badgeLabel,
                                style: pw.TextStyle(
                                  fontSize: 8,
                                  fontWeight: pw.FontWeight.bold,
                                  color: _textSecondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        pw.SizedBox(height: 6),
                        pw.Text(
                          headlineText,
                          style: pw.TextStyle(
                            fontSize: 12.5,
                            fontWeight: pw.FontWeight.bold,
                            color: _textPrimary,
                          ),
                        ),
                        pw.SizedBox(height: 4),
                        pw.Text(
                          analysisResult.recognizedFood.trim().isEmpty
                              ? '음식 분석 결과'
                              : analysisResult.recognizedFood.trim(),
                          style: const pw.TextStyle(
                            fontSize: 10,
                            color: _textSecondary,
                          ),
                        ),
                        if (analysisResult.cautionPoints.isNotEmpty) ...[
                          pw.SizedBox(height: 8),
                          _buildTagWrap(analysisResult.cautionPoints),
                        ],
                        if (healthConditions.isNotEmpty) ...[
                          pw.SizedBox(height: 8),
                          pw.Text(
                            '판독 기준 건강 조건',
                            style: pw.TextStyle(
                              fontSize: 8,
                              fontWeight: pw.FontWeight.bold,
                              color: _textSecondary,
                            ),
                          ),
                          pw.SizedBox(height: 3),
                          _buildTagWrap(healthConditions),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ];

          if (analysisResult.evaluation.trim().isNotEmpty) {
            widgets.addAll([
              pw.SizedBox(height: 12),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(14),
                decoration: pw.BoxDecoration(
                  color: _softTintColor,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(
                    color: const PdfColor.fromInt(0xFFB2DFDB),
                  ),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '종합 평가',
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: _primaryColor,
                      ),
                    ),
                    pw.SizedBox(height: 5),
                    pw.Text(
                      analysisResult.evaluation.trim(),
                      style: const pw.TextStyle(
                        fontSize: 10,
                        color: _textPrimary,
                        lineSpacing: 3.5,
                      ),
                    ),
                  ],
                ),
              ),
            ]);
          }

          if (analysisResult.eatingTips.isNotEmpty) {
            widgets.addAll([
              pw.SizedBox(height: 12),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(14),
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(
                    color: const PdfColor.fromInt(0xFFB2DFDB),
                  ),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      '이렇게 드시면 좋아요 (섭취 꿀팁)',
                      style: pw.TextStyle(
                        fontSize: 10.5,
                        fontWeight: pw.FontWeight.bold,
                        color: _primaryColor,
                      ),
                    ),
                    pw.SizedBox(height: 6),
                    ...analysisResult.eatingTips.asMap().entries.map(
                          (entry) => pw.Padding(
                            padding: const pw.EdgeInsets.only(bottom: 4),
                            child: pw.Text(
                              '${entry.key + 1}. ${entry.value}',
                              style: const pw.TextStyle(
                                fontSize: 9.5,
                                color: _textPrimary,
                                lineSpacing: 2.5,
                              ),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ]);
          }

          if (analysisResult.avoidFoods.isNotEmpty) {
            widgets.addAll([
              pw.SizedBox(height: 10),
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(12),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFFFEF2F2),
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(
                    color: const PdfColor.fromInt(0xFFFECACA),
                  ),
                ),
                child: pw.Text(
                  '피하거나 줄이면 좋은 항목: ${analysisResult.avoidFoods.join(', ')}',
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: _dangerColor,
                  ),
                ),
              ),
            ]);
          }

          widgets.addAll([
            pw.SizedBox(height: 16),
            _buildSectionHeading(
              '${analysisResult.photoType.recommendationsHeading} (${analysisResult.recommendations.length}개)',
            ),
            pw.SizedBox(height: 8),
          ]);

          if (analysisResult.recommendations.isEmpty) {
            widgets.add(
              pw.Container(
                width: double.infinity,
                padding: const pw.EdgeInsets.all(18),
                decoration: pw.BoxDecoration(
                  color: _surfaceGray,
                  borderRadius: pw.BorderRadius.circular(10),
                  border: pw.Border.all(color: _borderColor),
                ),
                child: pw.Text(
                  '이 메뉴에서 현재 건강 상태에 적합한 추천 음식을 찾지 못했습니다.',
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: _textSecondary,
                  ),
                ),
              ),
            );
          } else {
            for (int i = 0; i < analysisResult.recommendations.length; i++) {
              final rec = analysisResult.recommendations[i];
              final isPicked = selected.contains(rec.name);
              widgets.add(
                pw.Container(
                  width: double.infinity,
                  margin: const pw.EdgeInsets.only(bottom: 10),
                  padding: const pw.EdgeInsets.all(13),
                  decoration: pw.BoxDecoration(
                    color: isPicked ? _softTintColor : PdfColors.white,
                    borderRadius: pw.BorderRadius.circular(10),
                    border: pw.Border.all(
                      color: isPicked ? _primaryColor : _borderColor,
                      width: isPicked ? 1.2 : 0.8,
                    ),
                  ),
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Row(
                        children: [
                          pw.Container(
                            width: 20,
                            height: 20,
                            alignment: pw.Alignment.center,
                            decoration: const pw.BoxDecoration(
                              color: _primaryColor,
                              shape: pw.BoxShape.circle,
                            ),
                            child: pw.Text(
                              '${i + 1}',
                              style: pw.TextStyle(
                                fontSize: 9.5,
                                fontWeight: pw.FontWeight.bold,
                                color: PdfColors.white,
                              ),
                            ),
                          ),
                          pw.SizedBox(width: 8),
                          pw.Expanded(
                            child: pw.Text(
                              rec.name,
                              style: pw.TextStyle(
                                fontSize: 12,
                                fontWeight: pw.FontWeight.bold,
                                color: _textPrimary,
                              ),
                            ),
                          ),
                          if (isPicked) ...[
                            pw.Container(
                              padding: const pw.EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: pw.BoxDecoration(
                                color: _primaryColor,
                                borderRadius: pw.BorderRadius.circular(10),
                              ),
                              child: pw.Text(
                                '선택함',
                                style: pw.TextStyle(
                                  fontSize: 8,
                                  fontWeight: pw.FontWeight.bold,
                                  color: PdfColors.white,
                                ),
                              ),
                            ),
                            pw.SizedBox(width: 6),
                          ],
                          _buildScoreBadge(rec.compatibilityScore),
                        ],
                      ),
                      if (rec.description.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 8),
                        pw.Text(
                          rec.description.trim(),
                          style: const pw.TextStyle(
                            fontSize: 9.5,
                            color: _textPrimary,
                            lineSpacing: 3,
                          ),
                        ),
                      ],
                      if (rec.source.trim().isNotEmpty) ...[
                        pw.SizedBox(height: 6),
                        pw.Text(
                          '출처: ${rec.source.trim()}',
                          style: const pw.TextStyle(
                            fontSize: 8.5,
                            color: _textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            }
          }

          return widgets;
        },
      ),
    );

    return Uint8List.fromList(await pdf.save());
  }

  /// Writes [pdfBytes] into a temporary `.pdf` file ready for sharing.
  static Future<File> savePdfToTempFile(
    Uint8List pdfBytes, {
    required String filePrefix,
    String? outputDirPath,
    DateTime? now,
  }) async {
    final timestamp = now ?? DateTime.now();
    final dirPath = outputDirPath ?? (await getTemporaryDirectory()).path;
    final sanitizedPrefix =
        filePrefix.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final fileName =
        '${sanitizedPrefix}_${DateFormat('yyyyMMdd_HHmmss').format(timestamp)}.pdf';
    final file = File(p.join(dirPath, fileName));
    await file.writeAsBytes(pdfBytes, flush: true);
    AppLogger.info('PDF 파일 생성 완료: ${file.path} (${pdfBytes.length} bytes)');
    return file;
  }

  static Future<({pw.Font regular, pw.Font bold})> _resolveFonts({
    Uint8List? regularFontBytes,
    Uint8List? boldFontBytes,
  }) async {
    if (regularFontBytes != null) {
      final reg = pw.Font.ttf(ByteData.sublistView(regularFontBytes));
      final bold = boldFontBytes != null
          ? pw.Font.ttf(ByteData.sublistView(boldFontBytes))
          : reg;
      return (regular: reg, bold: bold);
    }

    if (_cachedRegularFont != null && _cachedBoldFont != null) {
      return (regular: _cachedRegularFont!, bold: _cachedBoldFont!);
    }

    final regularData = await rootBundle.load(regularFontAssetPath);
    final boldData = await rootBundle.load(boldFontAssetPath);
    _cachedRegularFont = pw.Font.ttf(regularData);
    _cachedBoldFont = pw.Font.ttf(boldData);
    return (regular: _cachedRegularFont!, bold: _cachedBoldFont!);
  }

  static pw.Widget _buildReportBanner({
    required String title,
    required String subtitle,
    required String badgeText,
    required DateTime generatedAt,
  }) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.all(18),
      decoration: pw.BoxDecoration(
        color: _primaryColor,
        borderRadius: pw.BorderRadius.circular(12),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  title,
                  style: pw.TextStyle(
                    fontSize: 18,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                  ),
                ),
                pw.SizedBox(height: 4),
                pw.Text(
                  subtitle,
                  style: const pw.TextStyle(
                    fontSize: 10,
                    color: PdfColor.fromInt(0xFFE0F2F1),
                  ),
                ),
              ],
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: pw.BoxDecoration(
                  color: _accentColor,
                  borderRadius: pw.BorderRadius.circular(12),
                ),
                child: pw.Text(
                  badgeText,
                  style: pw.TextStyle(
                    fontSize: 9.5,
                    fontWeight: pw.FontWeight.bold,
                    color: PdfColors.white,
                  ),
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Text(
                '생성일 ${DateFormat('yyyy.MM.dd HH:mm').format(generatedAt)}',
                style: const pw.TextStyle(
                  fontSize: 8.5,
                  color: PdfColor.fromInt(0xFFB2DFDB),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildContinuationHeader(String title) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 12),
      padding: const pw.EdgeInsets.only(bottom: 6),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          bottom: pw.BorderSide(color: _borderColor, width: 0.7),
        ),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(
            title,
            style: pw.TextStyle(
              fontSize: 9,
              fontWeight: pw.FontWeight.bold,
              color: _primaryColor,
            ),
          ),
          pw.Text(
            'What Eat',
            style: const pw.TextStyle(
              fontSize: 8.5,
              color: _textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildFooter(pw.Context context) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 10),
      padding: const pw.EdgeInsets.only(top: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(
          top: pw.BorderSide(color: _borderColor, width: 0.7),
        ),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Expanded(
            child: pw.Text(
              _medicalDisclaimer,
              style: const pw.TextStyle(
                fontSize: 7.5,
                color: _textSecondary,
              ),
            ),
          ),
          pw.SizedBox(width: 12),
          pw.Text(
            '${context.pageNumber} / ${context.pagesCount}',
            style: pw.TextStyle(
              fontSize: 8.5,
              fontWeight: pw.FontWeight.bold,
              color: _textSecondary,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildSectionHeading(String text) {
    return pw.Row(
      children: [
        pw.Container(
          width: 4,
          height: 14,
          decoration: pw.BoxDecoration(
            color: _primaryColor,
            borderRadius: pw.BorderRadius.circular(2),
          ),
        ),
        pw.SizedBox(width: 7),
        pw.Text(
          text,
          style: pw.TextStyle(
            fontSize: 12.5,
            fontWeight: pw.FontWeight.bold,
            color: _textPrimary,
          ),
        ),
      ],
    );
  }

  static pw.Widget _buildPeriodSummarySection(_PeriodStats stats) {
    final avgScoreText = stats.averageScore != null
        ? '${(stats.averageScore! * 100).round()}%'
        : '-';
    final mealTypeSummary = MealType.values
        .map((type) => '${type.label} ${stats.mealTypeCounts[type] ?? 0}')
        .join('  ·  ');

    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Row(
          children: [
            pw.Expanded(
              child: _buildKpiBox('총 식사 기록', '${stats.totalMeals}끼'),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: _buildKpiBox('평균 건강 적합도', avgScoreText),
            ),
            pw.SizedBox(width: 10),
            pw.Expanded(
              child: _buildKpiBox('기록한 날짜', '${stats.distinctDaysCount}일'),
            ),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Container(
          padding: const pw.EdgeInsets.all(12),
          decoration: pw.BoxDecoration(
            color: _surfaceGray,
            borderRadius: pw.BorderRadius.circular(10),
            border: pw.Border.all(color: _borderColor),
          ),
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.SizedBox(
                    width: 82,
                    child: pw.Text(
                      '끼니별 분포',
                      style: pw.TextStyle(
                        fontSize: 9,
                        fontWeight: pw.FontWeight.bold,
                        color: _textSecondary,
                      ),
                    ),
                  ),
                  pw.Expanded(
                    child: pw.Text(
                      mealTypeSummary,
                      style: const pw.TextStyle(
                        fontSize: 9.5,
                        color: _textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
              if (stats.topFoods.isNotEmpty) ...[
                pw.SizedBox(height: 6),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.SizedBox(
                      width: 82,
                      child: pw.Text(
                        '자주 기록한 음식',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                          color: _textSecondary,
                        ),
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        stats.topFoods.join(', '),
                        style: const pw.TextStyle(
                          fontSize: 9.5,
                          color: _textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (stats.healthConditions.isNotEmpty) ...[
                pw.SizedBox(height: 6),
                pw.Row(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.SizedBox(
                      width: 82,
                      child: pw.Text(
                        '관리 중인 조건',
                        style: pw.TextStyle(
                          fontSize: 9,
                          fontWeight: pw.FontWeight.bold,
                          color: _textSecondary,
                        ),
                      ),
                    ),
                    pw.Expanded(
                      child: pw.Text(
                        stats.healthConditions.join(', '),
                        style: const pw.TextStyle(
                          fontSize: 9.5,
                          color: _primaryColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  static pw.Widget _buildKpiBox(String label, String value) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: pw.BoxDecoration(
        color: _softTintColor,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: const PdfColor.fromInt(0xFFB2DFDB)),
      ),
      child: pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Text(
            label,
            style: const pw.TextStyle(
              fontSize: 8.5,
              color: _textSecondary,
            ),
          ),
          pw.SizedBox(height: 4),
          pw.Text(
            value,
            style: pw.TextStyle(
              fontSize: 15,
              fontWeight: pw.FontWeight.bold,
              color: _primaryColor,
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildMealRecordCard(
    Meal meal, {
    pw.MemoryImage? image,
  }) {
    final trimmedDescription = _truncate(meal.description.trim(), 380);

    return pw.Container(
      padding: const pw.EdgeInsets.all(12),
      decoration: pw.BoxDecoration(
        color: PdfColors.white,
        borderRadius: pw.BorderRadius.circular(10),
        border: pw.Border.all(color: _borderColor),
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Container(
            width: 76,
            height: 76,
            decoration: pw.BoxDecoration(
              color: _surfaceGray,
              borderRadius: pw.BorderRadius.circular(8),
              border: pw.Border.all(color: _borderColor),
            ),
            child: image != null
                ? pw.ClipRRect(
                    horizontalRadius: 8,
                    verticalRadius: 8,
                    child: pw.Image(image, fit: pw.BoxFit.cover),
                  )
                : pw.Center(
                    child: pw.Text(
                      '사진 없음',
                      style: const pw.TextStyle(
                        fontSize: 8,
                        color: _textSecondary,
                      ),
                    ),
                  ),
          ),
          pw.SizedBox(width: 12),
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Row(
                  children: [
                    pw.Container(
                      padding: const pw.EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2.5,
                      ),
                      decoration: pw.BoxDecoration(
                        color: _primaryColor,
                        borderRadius: pw.BorderRadius.circular(8),
                      ),
                      child: pw.Text(
                        meal.mealType.label,
                        style: pw.TextStyle(
                          fontSize: 8,
                          fontWeight: pw.FontWeight.bold,
                          color: PdfColors.white,
                        ),
                      ),
                    ),
                    pw.SizedBox(width: 6),
                    pw.Expanded(
                      child: pw.Text(
                        _formatKoreanDateTime(meal.date),
                        style: const pw.TextStyle(
                          fontSize: 8.5,
                          color: _textSecondary,
                        ),
                      ),
                    ),
                    if (meal.compatibilityScore != null)
                      _buildScoreBadge(meal.compatibilityScore!),
                  ],
                ),
                pw.SizedBox(height: 5),
                pw.Text(
                  meal.name,
                  style: pw.TextStyle(
                    fontSize: 11.5,
                    fontWeight: pw.FontWeight.bold,
                    color: _textPrimary,
                  ),
                ),
                if (meal.memo.trim().isNotEmpty) ...[
                  pw.SizedBox(height: 5),
                  pw.Container(
                    width: double.infinity,
                    padding: const pw.EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: pw.BoxDecoration(
                      color: _softTintColor,
                      borderRadius: pw.BorderRadius.circular(6),
                    ),
                    child: pw.Text(
                      '메모: ${meal.memo.trim()}',
                      style: const pw.TextStyle(
                        fontSize: 8.5,
                        color: _textPrimary,
                      ),
                    ),
                  ),
                ],
                if (trimmedDescription.isNotEmpty) ...[
                  pw.SizedBox(height: 5),
                  pw.Text(
                    trimmedDescription,
                    style: const pw.TextStyle(
                      fontSize: 8.8,
                      color: _textSecondary,
                      lineSpacing: 2.5,
                    ),
                  ),
                ],
                if (meal.healthConditions.isNotEmpty) ...[
                  pw.SizedBox(height: 6),
                  _buildTagWrap(meal.healthConditions),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildScoreBadge(double score) {
    final normalized = score.clamp(0.0, 1.0);
    final PdfColor color;
    if (normalized >= 0.8) {
      color = _primaryColor;
    } else if (normalized >= 0.6) {
      color = _amberColor;
    } else {
      color = _dangerColor;
    }

    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
      decoration: pw.BoxDecoration(
        color: color,
        borderRadius: pw.BorderRadius.circular(8),
      ),
      child: pw.Text(
        '적합도 ${(normalized * 100).round()}%',
        style: pw.TextStyle(
          fontSize: 8,
          fontWeight: pw.FontWeight.bold,
          color: PdfColors.white,
        ),
      ),
    );
  }

  static pw.Widget _buildTagWrap(List<String> tags) {
    return pw.Wrap(
      spacing: 5,
      runSpacing: 4,
      children: tags
          .map(
            (tag) => pw.Container(
              padding: const pw.EdgeInsets.symmetric(
                horizontal: 6,
                vertical: 2,
              ),
              decoration: pw.BoxDecoration(
                color: _softTintColor,
                borderRadius: pw.BorderRadius.circular(6),
                border: pw.Border.all(
                  color: const PdfColor.fromInt(0xFFB2DFDB),
                  width: 0.6,
                ),
              ),
              child: pw.Text(
                tag,
                style: pw.TextStyle(
                  fontSize: 7.8,
                  fontWeight: pw.FontWeight.bold,
                  color: _primaryColor,
                ),
              ),
            ),
          )
          .toList(),
    );
  }

  static pw.MemoryImage? _tryLoadMealMemoryImage(
    Meal meal, {
    required String documentsDirPath,
  }) {
    Uint8List? bytes;
    final resolvedFile = MealImageStorage.resolveImageFileSync(
      meal.imagePath,
      documentsDirPath: documentsDirPath,
    );
    if (resolvedFile != null && resolvedFile.existsSync()) {
      try {
        bytes = resolvedFile.readAsBytesSync();
      } catch (e) {
        AppLogger.warning('PDF 이미지 파일 읽기 실패 (${meal.imagePath}): $e');
      }
    } else if (meal.imageData != null && meal.imageData!.isNotEmpty) {
      bytes = Uint8List.fromList(meal.imageData!);
    }
    return _safeMemoryImage(bytes);
  }

  /// Decodes image bytes into a [pw.MemoryImage] safely so unsupported or
  /// corrupted image files never abort PDF generation.
  static pw.MemoryImage? _safeMemoryImage(Uint8List? bytes) {
    if (bytes == null || bytes.length < 8) return null;
    try {
      final image = pw.MemoryImage(bytes);
      final width = image.width;
      final height = image.height;
      if (width == null || height == null || width <= 0 || height <= 0) {
        return null;
      }
      return image;
    } catch (e) {
      AppLogger.warning('PDF 이미지 디코딩 건너뜀: $e');
      return null;
    }
  }

  static _PeriodStats _computePeriodStats(List<Meal> meals) {
    final mealTypeCounts = <MealType, int>{
      for (final type in MealType.values) type: 0,
    };
    final distinctDays = <String>{};
    final foodFrequency = <String, int>{};
    final conditionSet = <String>{};
    double scoreSum = 0.0;
    int scoredCount = 0;

    for (final meal in meals) {
      mealTypeCounts[meal.mealType] = (mealTypeCounts[meal.mealType] ?? 0) + 1;
      distinctDays.add(DateFormat('yyyy-MM-dd').format(meal.date));
      if (meal.compatibilityScore != null) {
        scoreSum += meal.compatibilityScore!;
        scoredCount++;
      }
      for (final rawName in meal.name.split(',')) {
        final name = rawName.trim();
        if (name.isNotEmpty) {
          foodFrequency[name] = (foodFrequency[name] ?? 0) + 1;
        }
      }
      for (final condition in meal.healthConditions) {
        if (condition.trim().isNotEmpty) {
          conditionSet.add(condition.trim());
        }
      }
    }

    final sortedFoods = foodFrequency.entries.toList()
      ..sort((a, b) {
        final diff = b.value.compareTo(a.value);
        return diff != 0 ? diff : a.key.compareTo(b.key);
      });

    return _PeriodStats(
      totalMeals: meals.length,
      distinctDaysCount: distinctDays.length,
      averageScore: scoredCount > 0 ? scoreSum / scoredCount : null,
      mealTypeCounts: mealTypeCounts,
      topFoods: sortedFoods.take(5).map((e) => e.key).toList(),
      healthConditions: conditionSet.toList(),
    );
  }

  static String _formatKoreanDateTime(DateTime date) {
    final weekday = _koreanWeekdays[date.weekday - 1];
    return '${DateFormat('yyyy.MM.dd').format(date)} ($weekday) ${DateFormat('HH:mm').format(date)}';
  }

  static PdfColor _trafficPdfColor(TrafficLightStatus status) {
    switch (status) {
      case TrafficLightStatus.green:
        return const PdfColor.fromInt(0xFF16A34A);
      case TrafficLightStatus.yellow:
        return _amberColor;
      case TrafficLightStatus.red:
        return _dangerColor;
    }
  }

  static String _truncate(String value, int maxLength) {
    if (value.length <= maxLength) return value;
    return '${value.substring(0, maxLength).trimRight()}...';
  }
}

class _PeriodStats {
  final int totalMeals;
  final int distinctDaysCount;
  final double? averageScore;
  final Map<MealType, int> mealTypeCounts;
  final List<String> topFoods;
  final List<String> healthConditions;

  const _PeriodStats({
    required this.totalMeals,
    required this.distinctDaysCount,
    required this.averageScore,
    required this.mealTypeCounts,
    required this.topFoods,
    required this.healthConditions,
  });
}
