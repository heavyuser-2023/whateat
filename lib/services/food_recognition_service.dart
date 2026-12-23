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
      'photo_type': {
        'type': 'STRING',
        'enum': ['meal', 'menu', 'nutrition_label'],
        'description': '사진 유형 (meal: 실제 음식/밥상, menu: 메뉴판/배달앱, nutrition_label: 영양성분표/원재료)',
      },
      'traffic_light': {
        'type': 'STRING',
        'enum': ['green', 'yellow', 'red'],
        'description': '건강 목표/상태 기준 식단 신호등 판정 (green: 안심, yellow: 조절 필요, red: 주의)',
      },
      'headline': {
        'type': 'STRING',
        'description': '3초 만에 읽히는 한 줄 핵심 판정 요약 (35자 이내)',
      },
      'recognized_food': {
        'type': 'STRING',
        'description': '인식된 주 요리 음식, 메뉴판 종류 또는 제품 이름',
      },
      'evaluation': {
        'type': 'STRING',
        'description': '건강 상태를 고려한 전반적인 평가 (객관적이고 과학적인 근거 기반, 2~3문장)',
      },
      'eating_tips': {
        'type': 'ARRAY',
        'description': '바로 실천할 수 있는 현실적인 섭취 꿀팁 2~3개',
        'items': {'type': 'STRING'},
      },
      'caution_points': {
        'type': 'ARRAY',
        'description': '주의해야 할 핵심 영양소/성분 태그 0~4개 (예: 나트륨 주의, 당류 높음)',
        'items': {'type': 'STRING'},
      },
      'avoid_foods': {
        'type': 'ARRAY',
        'description': '피하면 좋은 메뉴, 주의 원재료, 또는 줄이면 좋은 구성 요소 0~3개',
        'items': {'type': 'STRING'},
      },
      'recommendations': {
        'type': 'ARRAY',
        'description': '사진 유형에 맞는 음식 적합도 평가 또는 추천 음식 목록',
        'items': {
          'type': 'OBJECT',
          'properties': {
            'name': {
              'type': 'STRING',
              'description': '음식 또는 제품 이름',
            },
            'description': {
              'type': 'STRING',
              'description': '적합도 이유 및 과학적 근거 설명',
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
    'required': [
      'photo_type',
      'traffic_light',
      'headline',
      'recognized_food',
      'evaluation',
      'eating_tips',
      'caution_points',
      'avoid_foods',
      'recommendations',
    ],
    'propertyOrdering': [
      'photo_type',
      'traffic_light',
      'headline',
      'recognized_food',
      'evaluation',
      'eating_tips',
      'caution_points',
      'avoid_foods',
      'recommendations',
    ],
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
          .whereType<Map>()
          .map((item) => FoodRecommendation.fromMap(Map<String, dynamic>.from(item)))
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

      final photoType = AnalysisPhotoType.fromStorage(
        jsonResponse['photo_type']?.toString(),
      );

      final double? topScore = recommendations.isNotEmpty
          ? recommendations
              .map((r) => r.compatibilityScore)
              .reduce((a, b) => a > b ? a : b)
          : null;

      final trafficLight = TrafficLightStatus.fromStorage(
        jsonResponse['traffic_light']?.toString(),
        fallbackScore: topScore,
      );

      final String headline = jsonResponse['headline']?.toString().trim() ?? '';
      final List<String> eatingTips = _parseStringList(jsonResponse['eating_tips']);
      final List<String> cautionPoints = _parseStringList(jsonResponse['caution_points']);
      final List<String> avoidFoods = _parseStringList(jsonResponse['avoid_foods']);

      return FoodAnalysisResult(
        recognizedFood: recognizedFoodString,
        evaluation: evaluationString,
        recommendations: recommendations,
        photoType: photoType,
        trafficLight: trafficLight,
        headline: headline,
        eatingTips: eatingTips,
        cautionPoints: cautionPoints,
        avoidFoods: avoidFoods,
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

  List<String> _parseStringList(dynamic raw) {
    if (raw is! List) return const [];
    return raw
        .map((item) => item?.toString().trim() ?? '')
        .where((text) => text.isNotEmpty)
        .toList();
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