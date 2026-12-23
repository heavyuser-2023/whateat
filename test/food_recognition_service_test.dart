import 'package:flutter_test/flutter_test.dart';
import 'package:what_eat/services/food_recognition_service.dart';

void main() {
  final service = FoodRecognitionService();

  group('FoodRecognitionService Gemini 3.5 Flash-Lite configuration', () {
    test('uses gemini-3.5-flash-lite endpoint', () {
      expect(FoodRecognitionService.modelId, 'gemini-3.5-flash-lite');
      expect(FoodRecognitionService.thinkingLevel, 'LOW');
      expect(
        service.baseUrl,
        'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent',
      );
    });

    test('builds request payload with LOW thinkingLevel, Structured Outputs, and no deprecated sampling params', () {
      final payload = service.buildRequestPayload('test prompt', 'YWJj');
      final generationConfig = payload['generationConfig'] as Map<String, dynamic>;

      expect(generationConfig['maxOutputTokens'], 8192);
      expect(generationConfig['responseMimeType'], 'application/json');
      expect(generationConfig['responseSchema'], FoodRecognitionService.responseSchema);
      expect(generationConfig['thinkingConfig'], {'thinkingLevel': 'LOW'});
      expect(generationConfig.containsKey('temperature'), isFalse);
      expect(generationConfig.containsKey('topK'), isFalse);
      expect(generationConfig.containsKey('topP'), isFalse);

      final schema = generationConfig['responseSchema'] as Map<String, dynamic>;
      expect(schema['type'], 'OBJECT');
      expect(schema['required'], [
        'photo_type',
        'traffic_light',
        'headline',
        'recognized_food',
        'evaluation',
        'eating_tips',
        'caution_points',
        'avoid_foods',
        'recommendations',
      ]);
      final props = schema['properties'] as Map<String, dynamic>;
      expect((props['photo_type'] as Map<String, dynamic>)['enum'], [
        'meal',
        'menu',
        'nutrition_label',
      ]);
      expect((props['traffic_light'] as Map<String, dynamic>)['enum'], [
        'green',
        'yellow',
        'red',
      ]);
      final itemSchema = (props['recommendations'] as Map<String, dynamic>)['items']
          as Map<String, dynamic>;
      expect(
        itemSchema['required'],
        ['name', 'description', 'compatibilityScore', 'source'],
      );
    });
  });

  group('FoodRecognitionService usageMetadata logging and parsing', () {
    test('formats usageMetadata including thoughts tokens, cost, and latency', () {
      final response = {
        'usageMetadata': {
          'promptTokenCount': 1600,
          'candidatesTokenCount': 500,
          'thoughtsTokenCount': 300,
          'totalTokenCount': 2400,
        },
      };

      final logLine = service.formatUsageMetadata(response, elapsedMs: 1234);

      expect(logLine, isNotNull);
      expect(logLine, contains('gemini-3.5-flash-lite / LOW'));
      expect(logLine, contains('prompt: 1600'));
      expect(logLine, contains('output: 500'));
      expect(logLine, contains('thoughts: 300'));
      expect(logLine, contains('cached: 0'));
      expect(logLine, contains('total: 2400'));
      // 1600 * 0.30 / 1M + (500 + 300) * 2.50 / 1M = 0.000480 + 0.002000 = 0.002480
      expect(logLine, contains('estCost: \$0.002480'));
      expect(logLine, contains('latency: 1234ms'));
    });

    test('returns null when usageMetadata is missing', () {
      expect(service.formatUsageMetadata({}), isNull);
    });

    test('parses pure JSON Structured Outputs response with 3-mode traffic light fields cleanly', () {
      final response = {
        'candidates': [
          {
            'content': {
              'parts': [
                {
                  'text':
                      '{"photo_type":"meal","traffic_light":"green","headline":"혈당 부담이 낮은 균형 잡힌 한 끼예요","recognized_food":"연어 샐러드","evaluation":"오메가-3가 풍부합니다.","eating_tips":["채소를 먼저 드세요","드레싱은 찍어 드세요"],"caution_points":["드레싱 당류 체크"],"avoid_foods":["크루통 과다"],"recommendations":[{"name":"연어 샐러드","description":"심혈관 건강에 도움이 됩니다.","compatibilityScore":0.92,"source":"https://www.heart.org/"}]}',
                },
              ],
            },
          },
        ],
        'usageMetadata': {
          'promptTokenCount': 1400,
          'candidatesTokenCount': 120,
          'thoughtsTokenCount': 180,
          'totalTokenCount': 1700,
        },
      };

      final result = service.parseGeminiResponse(response, elapsedMs: 620);

      expect(result.photoType.storageKey, 'meal');
      expect(result.trafficLight.storageKey, 'green');
      expect(result.headline, '혈당 부담이 낮은 균형 잡힌 한 끼예요');
      expect(result.recognizedFood, '연어 샐러드');
      expect(result.evaluation, '오메가-3가 풍부합니다.');
      expect(result.eatingTips, ['채소를 먼저 드세요', '드레싱은 찍어 드세요']);
      expect(result.cautionPoints, ['드레싱 당류 체크']);
      expect(result.avoidFoods, ['크루통 과다']);
      expect(result.recommendations, hasLength(1));
      expect(result.recommendations.first.name, '연어 샐러드');
      expect(result.recommendations.first.compatibilityScore, 0.92);
      expect(result.recommendations.first.source, 'https://www.heart.org/');
    });

    test('parses fenced JSON fallback and ignores thought parts if present', () {
      final response = {
        'candidates': [
          {
            'content': {
              'parts': [
                {'thought': true, 'text': 'internal reasoning'},
                {
                  'text': '''```json
{
  "recognized_food": "비빔밥",
  "evaluation": "채소가 풍부해 균형 잡힌 식사입니다.",
  "recommendations": [
    {
      "name": "비빔밥",
      "description": "식이섬유가 풍부합니다.",
      "compatibilityScore": 0.85,
      "source": "https://www.nhlbi.nih.gov/"
    }
  ]
}
```'''
                },
              ],
            },
          },
        ],
        'usageMetadata': {
          'promptTokenCount': 1500,
          'candidatesTokenCount': 400,
          'thoughtsTokenCount': 200,
          'totalTokenCount': 2100,
        },
      };

      final result = service.parseGeminiResponse(response, elapsedMs: 850);

      expect(result.recognizedFood, '비빔밥');
      expect(result.evaluation, '채소가 풍부해 균형 잡힌 식사입니다.');
      expect(result.recommendations, hasLength(1));
      expect(result.recommendations.first.name, '비빔밥');
      expect(result.recommendations.first.compatibilityScore, 0.85);
    });
  });
}
