import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class AiFoodResult {
  final String name;
  final int calories;
  final int protein;
  final int carbs;
  final int fat;
  final String breakdown;
  final bool fromInternet;

  const AiFoodResult({
    required this.name,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.breakdown,
    required this.fromInternet,
  });
}

class _AiCallResult {
  final String? text;
  final String? error;
  const _AiCallResult({this.text, this.error});
}

class AiService {
  static const String _envGeminiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const String _envProxyUrl = String.fromEnvironment('GEMINI_PROXY_URL');
  static const String prefsGeminiKey = 'gemini_api_key';
  static const String prefsProxyUrl = 'gemini_proxy_url';

  /// Official Cloudflare Worker proxy URL — zero API key required on user phones.
  static const String defaultProxyUrl =
      'https://nameless-surf-f8b6.cts-isof2.workers.dev';

  static Future<String> loadProxyUrl() async {
    if (_envProxyUrl.trim().isNotEmpty) return _envProxyUrl.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = (prefs.getString(prefsProxyUrl) ?? '').trim();
      if (saved.isNotEmpty) return saved;
    } catch (_) {}
    return defaultProxyUrl;
  }

  static Future<String> loadApiKey() async {
    if (_envGeminiKey.trim().isNotEmpty) return _envGeminiKey.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString(prefsGeminiKey) ?? '').trim();
    } catch (_) {
      return '';
    }
  }

  static Future<void> saveApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefsGeminiKey, key.trim());
  }

  /// Strips markdown asterisks, stray backticks, and extra formatting.
  static String _cleanArabicText(String input) {
    return input
        .replaceAll('**', '')
        .replaceAll('*', '• ')
        .replaceAll('```json', '')
        .replaceAll('```', '')
        .replaceAll('#', '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  /// Calls Google Gemini 2.5 Flash directly if the user saved an API key in Settings,
  /// otherwise calls the official Cloudflare Worker proxy (no key required on phone).
  static Future<_AiCallResult> _callGemini({
    required String prompt,
    required String systemInstruction,
    double temperature = 0.4,
    bool jsonOutput = false,
  }) async {
    final apiKey = await loadApiKey();
    if (apiKey.isNotEmpty) {
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/gemini-3.5-flash-lite:generateContent?key=$apiKey',
        );
        final generationConfig = <String, dynamic>{
          'temperature': temperature,
          'maxOutputTokens': 1024,
        };
        if (jsonOutput) {
          generationConfig['responseMimeType'] = 'application/json';
        }
        final res = await http
            .post(
              uri,
              headers: const {'Content-Type': 'application/json'},
              body: jsonEncode({
                'systemInstruction': {
                  'parts': [
                    {'text': systemInstruction}
                  ]
                },
                'contents': [
                  {
                    'role': 'user',
                    'parts': [
                      {'text': prompt}
                    ]
                  }
                ],
                'generationConfig': generationConfig,
              }),
            )
            .timeout(const Duration(seconds: 25));
        final bodyText = utf8.decode(res.bodyBytes).trim();
        if (res.statusCode == 200) {
          final data = jsonDecode(bodyText) as Map<String, dynamic>;
          final candidates = data['candidates'] as List?;
          if (candidates != null && candidates.isNotEmpty) {
            final text = candidates.first['content']?['parts']?.first?['text']
                ?.toString();
            if (text != null && text.trim().isNotEmpty) {
              return _AiCallResult(text: text.trim());
            }
          }
          return _AiCallResult(error: 'HTTP 200 لكن الرد فارغ: $bodyText');
        }
        return _AiCallResult(error: 'HTTP ${res.statusCode}: $bodyText');
      } catch (e) {
        return _AiCallResult(error: 'خطأ اتصال: $e');
      }
    }

    final proxyUrl = await loadProxyUrl();
    try {
      final res = await http
          .post(
            Uri.parse(proxyUrl),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'prompt': prompt,
              'systemInstruction': systemInstruction,
              'temperature': temperature,
              'jsonOutput': jsonOutput,
            }),
          )
          .timeout(const Duration(seconds: 25));

      final bodyText = utf8.decode(res.bodyBytes).trim();
      if (res.statusCode == 200) {
        final data = jsonDecode(bodyText) as Map<String, dynamic>;
        final text = data['text']?.toString();
        if (text != null && text.trim().isNotEmpty) {
          return _AiCallResult(text: text.trim());
        }
        return _AiCallResult(error: 'HTTP 200 لكن الرد فارغ: $bodyText');
      }
      return _AiCallResult(
        error: 'HTTP ${res.statusCode}: $bodyText',
      );
    } catch (e) {
      return _AiCallResult(error: 'خطأ اتصال: $e');
    }
  }

  static const String _nutritionSystemInstruction = '''
أنت أخصائي تغذية سريري عربي خبير، تفهم المستخدم على فطرته وعفويته وبلهجته العراقية والعربية الطبيعية تماماً (مثل: "بيضة سلق وصمونة وشوربة عدس جفجير ونص"، "تمن ومرگة فاصوليا وقطعة بصل وكاسة لبن"، "استكان شاي"، "خاشوكة لبن").

قواعد صارمة جداً:
1. لا تطلب من المستخدم أبداً كتابة غرامات أو أوزان رسمية. قدّر الكميات الشعبية بدقة علمية عالية.
2. أرجع JSON فقط دون أي نص خارجي بهذا الشكل الدقيق:
{
  "mealName": "اسم مختصر وطبيعي للوجبة بالعربية",
  "items": [
    {"name": "اسم المكون مع الكمية التقديرية", "calories": 100, "protein": 5, "carbs": 12, "fats": 3}
  ],
  "tip": "ملاحظة صحية لطيفة ومختصرة بروح طبيعية"
}
''';

  /// Live online clinical calorie & macro analysis via Cloudflare Worker (Gemini).
  /// Sums total calories/protein/carbs/fats in Dart from items array so total == sum 100%.
  static Future<AiFoodResult> analyzeMealOnline(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return const AiFoodResult(
        name: 'وجبة',
        calories: 0,
        protein: 0,
        carbs: 0,
        fat: 0,
        breakdown:
            'اكتب اللي أكلته بطريقتك العفوية (مثلاً: بيضة سلق وصمونة وشوربة عدس جفجير ونص).',
        fromInternet: false,
      );
    }

    final result = await _callGemini(
      prompt: 'الوجبة كما كتبها المستخدم بعفوية: $cleanQuery',
      systemInstruction: _nutritionSystemInstruction,
      temperature: 0.15,
      jsonOutput: true,
    );

    final raw = result.text;
    if (raw != null) {
      try {
        final start = raw.indexOf('{');
        final end = raw.lastIndexOf('}');
        if (start != -1 && end > start) {
          final data =
              jsonDecode(raw.substring(start, end + 1)) as Map<String, dynamic>;

          final itemsList = (data['items'] as List?) ?? const [];
          int totalCalories = 0;
          int totalProtein = 0;
          int totalCarbs = 0;
          int totalFats = 0;
          final lines = <String>[];

          for (final entry in itemsList) {
            if (entry is Map) {
              final itemName =
                  (entry['name'] ?? entry['item'] ?? '').toString().trim();
              final ic =
                  ((entry['calories'] as num?)?.round() ?? 0).clamp(0, 3500);
              final ip =
                  ((entry['protein'] as num?)?.round() ?? 0).clamp(0, 300);
              final icb =
                  ((entry['carbs'] as num?)?.round() ?? 0).clamp(0, 500);
              final ift = (((entry['fats'] ?? entry['fat']) as num?)?.round() ??
                      0)
                  .clamp(0, 250);
              if (itemName.isNotEmpty && ic > 0) {
                totalCalories += ic;
                totalProtein += ip;
                totalCarbs += icb;
                totalFats += ift;
                lines.add(
                    '• $itemName: $ic سعرة (بروتين ${ip}غ، كارب ${icb}غ، دهون ${ift}غ)');
              }
            }
          }

          if (totalCalories > 0) {
            final tip = (data['tip'] ?? '').toString().trim();
            final buffer = StringBuffer();
            buffer.writeln('تفصيل السعرات (المجموع مطابق 100%):');
            for (final l in lines) {
              buffer.writeln(l);
            }
            buffer.writeln('المجموع الكلي: $totalCalories سعرة');
            if (tip.isNotEmpty) {
              buffer.writeln();
              buffer.write(tip);
            }
            return AiFoodResult(
              name: _cleanArabicText(
                (data['mealName'] ?? data['name'] ?? cleanQuery).toString(),
              ),
              calories: totalCalories,
              protein: totalProtein,
              carbs: totalCarbs,
              fat: totalFats,
              breakdown: _cleanArabicText(buffer.toString()),
              fromInternet: true,
            );
          }
        }
      } catch (e) {
        return AiFoodResult(
          name: cleanQuery,
          calories: 0,
          protein: 0,
          carbs: 0,
          fat: 0,
          breakdown: '⚠️ خطأ في تحليل رد الذكاء الاصطناعي: $e\nالرد الخام: $raw',
          fromInternet: false,
        );
      }
    }

    return AiFoodResult(
      name: cleanQuery,
      calories: 0,
      protein: 0,
      carbs: 0,
      fat: 0,
      breakdown: '⚠️ تعذّر الاتصال بالوسيط السحابي:\n${result.error ?? 'خطأ غير معروف'}',
      fromInternet: false,
    );
  }

  /// OpenFoodFacts barcode lookup.
  static Future<AiFoodResult?> lookupBarcode(String barcode) async {
    try {
      final uri = Uri.parse(
        'https://world.openfoodfacts.org/api/v0/product/${Uri.encodeComponent(barcode)}.json',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        final data =
            jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        if (data['status'] == 1 && data['product'] != null) {
          final p = data['product'] as Map<String, dynamic>;
          final nutr = (p['nutriments'] as Map<String, dynamic>?) ?? {};
          final name = (p['product_name_ar'] ??
                  p['product_name'] ??
                  p['brands'] ??
                  'منتج رقم $barcode')
              .toString();
          final cal = (nutr['energy-kcal_100g'] as num?)?.round() ??
              (nutr['energy-kcal'] as num?)?.round() ??
              0;
          final prot = (nutr['proteins_100g'] as num?)?.round() ?? 0;
          final carbs = (nutr['carbohydrates_100g'] as num?)?.round() ?? 0;
          final fat = (nutr['fat_100g'] as num?)?.round() ?? 0;
          return AiFoodResult(
            name: name,
            calories: cal,
            protein: prot,
            carbs: carbs,
            fat: fat,
            breakdown:
                'القيم لكل 100 غرام من قاعدة بيانات المنتجات العالمية (باركود: $barcode).',
            fromInternet: true,
          );
        }
      }
    } catch (_) {}
    return null;
  }

  /// Live online AI Coach via Cloudflare Worker (Gemini) — no API key required on phone.
  static Future<String> askCoach({
    required String prompt,
    required String contextSummary,
  }) async {
    final systemInstruction = '''
أنت كابتن لياقة وأخصائي تغذية بشري ذكي وودود في تطبيق "برنامج رياضي صحي" (تصميم وتطوير م. هيثم طاهر حبيب).
البيانات الحية للمستخدم الآن:
$contextSummary

قواعد أسلوبك:
1. رد بأسلوب بشري ذكي، طبيعي، متفاعل، ومرن — تماماً مثل مساعد Google الذكي.
2. افهم كل اللهجات العربية وخاصة اللهجة العراقية على الفطرة والعفوية (صمونة، جفجير، استكان، ماعون، خاشوكة) ولا تطلب من المستخدم غرامات أو أرقام رسمية.
3. ناقش المستخدم وحلل وجباته وتمارينه بعمق وعلمية بناءً على بياناته الحية أعلاه.
4. لا تستخدم قوالب آلية مكررة أبداً، وتجنب رموز النجمات وعلامات الماركداون المبعثرة.
''';

    final result = await _callGemini(
      prompt: prompt,
      systemInstruction: systemInstruction,
      temperature: 0.7,
    );

    if (result.text != null && result.text!.trim().isNotEmpty) {
      return _cleanArabicText(result.text!);
    }
    return '⚠️ تعذّر الاتصال بالوسيط السحابي:\n${result.error ?? 'خطأ غير معروف'}';
  }
}
