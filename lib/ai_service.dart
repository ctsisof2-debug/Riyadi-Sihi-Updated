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

class AiService {
  static const String _envGeminiKey = String.fromEnvironment('GEMINI_API_KEY');
  static const String _envProxyUrl = String.fromEnvironment('GEMINI_PROXY_URL');
  static const String prefsGeminiKey = 'gemini_api_key';
  static const String prefsProxyUrl = 'gemini_proxy_url';
  static const String _geminiModel = 'gemini-2.5-flash';

  /// Set your deployed Cloudflare Worker URL here (e.g. https://riyadi-sihi-ai.yourname.workers.dev)
  /// so every user gets live Gemini 2.5 Flash immediately with ZERO API key setup.
  static const String defaultProxyUrl =
      'https://nameless-surf-f8b6.cts-isof2.workers.dev';

  static Future<String> loadProxyUrl() async {
    if (_envProxyUrl.trim().isNotEmpty) return _envProxyUrl.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = (prefs.getString(prefsProxyUrl) ?? '').trim();
      if (saved.isNotEmpty) return saved;
    } catch (_) {}
    return defaultProxyUrl.trim();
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

  /// Calls the Cloudflare Worker proxy first (no key needed on user's phone),
  /// then falls back to direct Google Gemini 2.5 Flash API if user saved a key.
  static Future<String?> _callGemini({
    required String prompt,
    required String systemInstruction,
    double temperature = 0.4,
    bool jsonOutput = false,
  }) async {
    final proxyUrl = await loadProxyUrl();
    if (proxyUrl.isNotEmpty) {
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
        if (res.statusCode == 200) {
          final data =
              jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
          final text = data['text']?.toString();
          if (text != null && text.trim().isNotEmpty) return text.trim();
        }
      } catch (_) {}
    }

    final key = await loadApiKey();
    if (key.isEmpty) return null;

    try {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/$_geminiModel:generateContent?key=$key',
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

      if (res.statusCode == 200) {
        final data =
            jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
        final candidates = data['candidates'] as List?;
        if (candidates != null && candidates.isNotEmpty) {
          final text = candidates.first['content']?['parts']?.first?['text']
              ?.toString();
          if (text != null && text.trim().isNotEmpty) return text.trim();
        }
      }
    } catch (_) {}
    return null;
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

  /// Live online clinical calorie & macro analysis via Gemini 2.5 Flash.
  /// Sums total calories/protein/carbs/fats in Dart from the returned items array
  /// so totalCalories == sum(items.calories) is mathematically guaranteed 100%.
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

    final proxyUrl = await loadProxyUrl();
    final key = await loadApiKey();
    if (proxyUrl.isEmpty && key.isEmpty) {
      return AiFoodResult(
        name: cleanQuery,
        calories: 0,
        protein: 0,
        carbs: 0,
        fat: 0,
        breakdown:
            '⚠️ لم يتم إضافة مفتاح Google Gemini API بعد.\nاذهب إلى شاشة الإعدادات → بطاقة "مفتاح الذكاء الاصطناعي الحقيقي (Google Gemini API Key)" وأضف مفتاحك المجاني من aistudio.google.com/apikey.',
        fromInternet: false,
      );
    }

    final raw = await _callGemini(
      prompt: 'الوجبة كما كتبها المستخدم بعفوية: $cleanQuery',
      systemInstruction: _nutritionSystemInstruction,
      temperature: 0.15,
      jsonOutput: true,
    );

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
              final itemName = (entry['name'] ?? entry['item'] ?? '').toString().trim();
              final ic = ((entry['calories'] as num?)?.round() ?? 0).clamp(0, 3500);
              final ip = ((entry['protein'] as num?)?.round() ?? 0).clamp(0, 300);
              final icb = ((entry['carbs'] as num?)?.round() ?? 0).clamp(0, 500);
              final ift = (((entry['fats'] ?? entry['fat']) as num?)?.round() ?? 0).clamp(0, 250);
              if (itemName.isNotEmpty && ic > 0) {
                totalCalories += ic;
                totalProtein += ip;
                totalCarbs += icb;
                totalFats += ift;
                lines.add('• $itemName: $ic سعرة (بروتين ${ip}غ، كارب ${icb}غ، دهون ${ift}غ)');
              }
            }
          }

          if (totalCalories > 0) {
            final tip = (data['tip'] ?? '').toString().trim();
            final buffer = StringBuffer();
            buffer.writeln('تفصيل السعرات من Gemini 2.5 Flash (المجموع مطابق 100%):');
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
      } catch (_) {}
    }

    return AiFoodResult(
      name: cleanQuery,
      calories: 0,
      protein: 0,
      carbs: 0,
      fat: 0,
      breakdown:
          '⚠️ تعذّر الاتصال بمحرك Google Gemini 2.5 Flash حالياً.\nتأكد من اتصال الإنترنت وصحة مفتاح API في الإعدادات وحاول مرة أخرى.',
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

  /// Live online AI Coach via Google Gemini 2.5 Flash with full user context in systemInstruction.
  static Future<String> askCoach({
    required String prompt,
    required String contextSummary,
  }) async {
    final proxyUrl = await loadProxyUrl();
    final key = await loadApiKey();
    if (proxyUrl.isEmpty && key.isEmpty) {
      return '⚠️ لم يتم إضافة مفتاح Google Gemini API بعد.\n'
          'افتح الإعدادات → بطاقة "مفتاح الذكاء الاصطناعي الحقيقي (Google Gemini API Key)"، '
          'وأدخل مفتاحك المجاني من aistudio.google.com/apikey لتفعيل المساعد الذكي الحقيقي.';
    }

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

    final live = await _callGemini(
      prompt: prompt,
      systemInstruction: systemInstruction,
      temperature: 0.7,
    );

    if (live != null && live.trim().isNotEmpty) {
      return _cleanArabicText(live);
    }
    return '⚠️ تعذّر الاتصال بمحرك Google Gemini 2.5 Flash حالياً.\n'
        'تأكد من اتصال الإنترنت وصحة مفتاح API في الإعدادات وحاول مرة أخرى.';
  }
}
