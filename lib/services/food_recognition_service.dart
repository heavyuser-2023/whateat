import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_image_compress/flutter_image_compress.dart';
import '../models/food_analysis_result.dart';
import '../models/meal.dart';
import '../utils/logger.dart';
import 'prompt_config.dart';

class FoodRecognitionService {
  static final FoodRecognitionService _instance = FoodRecognitionService._internal();
  factory FoodRecognitionService() => _instance;

  static const String modelId = 'gemini-3.5-flash-lite';
  static const String thinkingLevel = 'LOW';
  static const double _inputPricePerMillion = 0.30;
  static const double _cachedInputPricePerMillion = 0.03;
  static const double _outputPricePerMillion = 2.50;

  static const Map<String, dynamic> responseSchema = {
    'type': 'OBJECT',
    'properties': {
      'recognized_food': {
        'type': 'STRING',
        'description': '인식된 주 요리 음식 이름',
      },
      'evaluation': {
        'type': 'STRING',
        'description': '건강 상태를 고려한 전반적인 평가 (객관적이고 과학적인 근거 기반)',
      },
      'recommendations': {
        'type': 'ARRAY',
        'description': '건강 상태에 적합한 추천 음식 목록 (인식된 음식 이름만 포함)',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'name': {
              'type': 'STRING',
              'description': '추천 음식 이름',
            },
            'description': {
              'type': 'STRING',
              'description': '왜 이 음식이 추천되는지 설명 (객관적이고 과학적인 근거 기반)',
            },
            'compatibilityScore': {
              'type': 'NUMBER',
              'description': '0.0에서 1.0 사이의 적합도 점수',
            },
            'source': {
              'type': 'STRING',
              'description': "검증 가능한 공식 출처 URL 또는 '출처 정보 없음'",
            },
          },
          'required': ['name', 'description', 'compatibilityScore', 'source'],
          'propertyOrdering': ['name', 'description', 'compatibilityScore', 'source'],
        },
      },
    },
    'required': ['recognized_food', 'evaluation', 'recommendations'],
    'propertyOrdering': ['recognized_food', 'evaluation', 'recommendations'],
  };
  
  final Dio _dio = Dio();

  FoodRecognitionService._internal() {
    _dio.interceptors.add(InterceptorsWrapper(
      onRequest: (options, handler) {
        AppLogger.info('API Request: ${options.method} ${options.uri}');
        return handler.next(options);
      },
      onResponse: (response, handler) {
        AppLogger.info('API Response: ${response.statusCode}');
        return handler.next(response);
      },
      onError: (DioException e, handler) {
        AppLogger.error('API Error: ${e.message}', e, e.stackTrace);
        return handler.next(e);
      },
    ));
  }
  
  final String baseUrl =
      'https://generativelanguage.googleapis.com/v1beta/models/$modelId:generateContent';
  
  // Get platform specific locale
  String get currentLanguageCode {
    final String deviceLocale = ui.PlatformDispatcher.instance.locale.languageCode;
    AppLogger.info('Detected device locale: $deviceLocale');
    return deviceLocale;
  }
  
  String getLanguageInstruction(String languageCode) {
    switch (languageCode) {
      case 'ko':
        return "반드시 한국어로 응답해주세요.";
      case 'en':
        return "Please respond in English.";
      case 'ja':
        return "必ず日本語で回答してください。";
      case 'zh':
        return "请用中文回答。";
      default:
        return "Please respond in $languageCode.";
    }
  }
  
  String get apiKey {
    String? key = dotenv.env['GOOGLE_API_KEY'];
    if (key == null || key.isEmpty) {
        AppLogger.warning('API Key is missing or empty');
    }
    return key ?? '';
  }
  
  String get apiUrl => '$baseUrl?key=$apiKey';

  @visibleForTesting
  Map<String, dynamic> buildRequestPayload(String promptText, String base64Image) {
    return {
      "contents": [
        {
          "role": "user",
          "parts": [
            { "text": promptText },
            { "inline_data": { "mime_type": "image/jpeg", "data": base64Image } }
          ]
        }
      ],
      "generationConfig": {
        "maxOutputTokens": 8192,
        "responseMimeType": "application/json",
        "responseSchema": responseSchema,
        "thinkingConfig": {
          "thinkingLevel": thinkingLevel,
        },
      },
    };
  }

  Future<List<FoodRecommendation>> recognizeFoodAndGetRecommendations(
    File imageFile,
    List<String> healthConditions, {
    List<Meal> recentMeals = const [],
  }) async {
    final result = await analyzeFoodImage(
      imageFile,
      healthConditions,
      recentMeals: recentMeals,
    );
    return result.recommendations;
  }

  Future<FoodAnalysisResult> analyzeFoodImage(
    File imageFile,
    List<String> healthConditions, {
    List<Meal> recentMeals = const [],
  }) async {
    try {
      const int maxImageSizeInBytes = 4 * 1024 * 1024; // 4MB limit
      final Uint8List imageBytes = await _compressImage(imageFile, maxImageSizeInBytes);
      final String base64Image = base64Encode(imageBytes);
      
      String langCode = currentLanguageCode;
      String langInstruction = getLanguageInstruction(langCode);
      
      final String healthConditionsText = healthConditions.isEmpty 
          ? '특별한 건강 상태가 없음'
          : healthConditions.join(', ');

      final recentMealsSummary = FoodRecognitionPrompts.formatRecentMealsSummary(recentMeals);
      final promptText = FoodRecognitionPrompts.foodAnalysisPrompt(
        healthConditionsText,
        langInstruction,
        recentMealsSummary: recentMealsSummary,
      );
      final payload = buildRequestPayload(promptText, base64Image);

      AppLogger.info(
        'Calling Gemini API ($modelId, thinkingLevel: $thinkingLevel, recentMeals: ${recentMeals.length}) via Dio... (Language: $langCode)',
      );
      final stopwatch = Stopwatch()..start();
      
      final response = await _dio.post(
        apiUrl,
        data: payload,
        options: Options(headers: { 'Content-Type': 'application/json' }),
      );
      stopwatch.stop();

      if (response.statusCode == 200) {
        return parseGeminiResponse(
          response.data,
          elapsedMs: stopwatch.elapsedMilliseconds,
        );
      } else {
        AppLogger.error('API Call Failed: ${response.statusCode} - ${response.data}');
        
        return FoodAnalysisResult(
          recognizedFood: '메뉴 분석 (API 호출 실패)',
          evaluation: 'API 연결에 문제가 있었습니다. 메뉴를 다시 분석해 주세요.',
          recommendations: []
        );
      }
    } on DioException catch (e) {
      AppLogger.error('Dio error during food recognition', e);
      String errorMsg = '분석에 실패했습니다. 네트워크 연결을 확인하고 다시 시도해 주세요.';
      if (e.type == DioExceptionType.connectionTimeout) {
        errorMsg = '연결 시간이 초과되었습니다. 다시 시도해 주세요.';
      }
      return FoodAnalysisResult(
        recognizedFood: '분석 오류',
        evaluation: errorMsg,
        recommendations: []
      );
    } catch (e, stack) {
      AppLogger.error('Food recognition error', e, stack);
      return FoodAnalysisResult(
        recognizedFood: '메뉴를 분석할 수 없습니다',
        evaluation: '분석 중 기술적인 오류가 발생했습니다. 다른 메뉴로 다시 시도해 주세요.',
        recommendations: []
      );
    }
  }

  @visibleForTesting
  String? formatUsageMetadata(Map<String, dynamic> response, {int? elapsedMs}) {
    final usage = response['usageMetadata'];
    if (usage is! Map) {
      return null;
    }

    final int promptTokens = (usage['promptTokenCount'] as num?)?.toInt() ?? 0;
    final int candidatesTokens = (usage['candidatesTokenCount'] as num?)?.toInt() ?? 0;
    final int thoughtsTokens = (usage['thoughtsTokenCount'] as num?)?.toInt() ?? 0;
    final int cachedTokens = (usage['cachedContentTokenCount'] as num?)?.toInt() ?? 0;
    final int totalTokens = (usage['totalTokenCount'] as num?)?.toInt() ??
        (promptTokens + candidatesTokens + thoughtsTokens);

    final int uncachedPromptTokens =
        promptTokens > cachedTokens ? promptTokens - cachedTokens : 0;
    final int billedOutputTokens = candidatesTokens + thoughtsTokens;
    final double estimatedCostUsd =
        (uncachedPromptTokens / 1000000.0) * _inputPricePerMillion +
        (cachedTokens / 1000000.0) * _cachedInputPricePerMillion +
        (billedOutputTokens / 1000000.0) * _outputPricePerMillion;

    final String latencyPart = elapsedMs != null ? ', latency: ${elapsedMs}ms' : '';
    return 'Gemini Usage ($modelId / $thinkingLevel) - '
        'prompt: $promptTokens, '
        'output: $candidatesTokens, '
        'thoughts: $thoughtsTokens, '
        'cached: $cachedTokens, '
        'total: $totalTokens, '
        'estCost: \$${estimatedCostUsd.toStringAsFixed(6)}'
        '$latencyPart';
  }

  void _logUsageMetadata(Map<String, dynamic> response, {int? elapsedMs}) {
    final summary = formatUsageMetadata(response, elapsedMs: elapsedMs);
    if (summary != null) {
      AppLogger.info(summary);
    } else {
      AppLogger.warning('Gemini API usageMetadata not found in response');
    }
  }

  @visibleForTesting
  FoodAnalysisResult parseGeminiResponse(
    Map<String, dynamic> response, {
    int? elapsedMs,
  }) {
    try {
      _logUsageMetadata(response, elapsedMs: elapsedMs);

      if (response['candidates'] == null || 
          response['candidates'].isEmpty || 
          response['candidates'][0]['content'] == null) {
            
        final finishReason = response['candidates']?[0]?['finishReason'] ?? 'UNKNOWN';
        AppLogger.warning('Invalid API Response (FinishReason: $finishReason)');
        
        return FoodAnalysisResult(
          recognizedFood: '오류',
          evaluation: 'API 응답을 처리하는 중 오류가 발생했습니다. (Reason: $finishReason)',
          recommendations: [],
        );
      }

      final List<dynamic> parts =
          (response['candidates'][0]['content']['parts'] as List<dynamic>?) ?? [];
      final String content = parts
          .where((part) => part is Map && part['thought'] != true && part['text'] != null)
          .map((part) => part['text'].toString())
          .join('\n');
      AppLogger.info('Response Content Length: ${content.length}');

      // Extract JSON (direct JSON first for Structured Outputs, fenced block fallback)
      final String trimmedContent = content.trim();
      String jsonString;

      if (trimmedContent.startsWith('{') && trimmedContent.endsWith('}')) {
        jsonString = trimmedContent;
      } else {
        final RegExp jsonRegExp = RegExp(r'```(json)?\s*(\{.*?\})\s*```', dotAll: true);
        final match = jsonRegExp.firstMatch(trimmedContent);
        if (match != null) {
          jsonString = match.group(2)!;
        } else {
          AppLogger.warning('Could not find JSON in response');
          return FoodAnalysisResult(
            recognizedFood: '오류',
            evaluation: 'API 응답에서 JSON 데이터를 추출하지 못했습니다.',
            recommendations: [],
          );
        }
      }

      final Map<String, dynamic> jsonResponse = jsonDecode(jsonString);

      final List<dynamic> recommendationsList = jsonResponse['recommendations'] ?? [];
      final List<FoodRecommendation> recommendations = recommendationsList
          .map((item) => FoodRecommendation.fromMap(item))
          .toList();

      String recognizedFoodString = '음식 이름 없음';
      if (jsonResponse['recognized_food'] != null) {
        if (jsonResponse['recognized_food'] is List) {
          recognizedFoodString = (jsonResponse['recognized_food'] as List).join(', ');
        } else {
          recognizedFoodString = jsonResponse['recognized_food'].toString();
        }
      }

      String evaluationString = '평가 정보 없음';
      if (jsonResponse['evaluation'] != null) {
        if (jsonResponse['evaluation'] is List) {
          evaluationString = (jsonResponse['evaluation'] as List).join(' ');
        } else {
          evaluationString = jsonResponse['evaluation'].toString();
        }
      }

      return FoodAnalysisResult(
        recognizedFood: recognizedFoodString,
        evaluation: evaluationString,
        recommendations: recommendations,
      );
    } catch (e, stack) {
      AppLogger.error('Response parsing error', e, stack);
      return FoodAnalysisResult(
        recognizedFood: '오류',
        evaluation: 'API 응답 파싱 중 오류가 발생했습니다: $e',
        recommendations: [],
      );
    }
  }

  Future<Uint8List> _compressImage(File imageFile, int maxSizeInBytes) async {
    try {
      final bytes = await imageFile.readAsBytes();
      
      if (bytes.length <= maxSizeInBytes) {
        return bytes;
      }
      
      AppLogger.info('Compressing image: ${bytes.length} bytes');
      
      int quality = 90;
      if (bytes.length > maxSizeInBytes * 2) quality = 70;
      if (bytes.length > maxSizeInBytes * 4) quality = 50;
      
      final Uint8List? compressedBytes = await FlutterImageCompress.compressWithFile(
        imageFile.absolute.path,
        quality: quality,
      );
      
      if (compressedBytes == null) {
        AppLogger.warning('Compression failed, using original');
        return bytes;
      }
      
      AppLogger.info('Compressed to: ${compressedBytes.length} bytes (Quality: $quality)');
      return compressedBytes;
    } catch (e) {
      AppLogger.error('Image compression error', e);
      return await imageFile.readAsBytes();
    }
  }
}