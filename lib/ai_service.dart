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
  static const String _prefsGeminiKey = 'gemini_api_key';
  static const String _geminiModel = 'gemini-2.0-flash';

  static Future<String> _getGeminiKey() async {
    if (_envGeminiKey.trim().isNotEmpty) return _envGeminiKey.trim();
    try {
      final prefs = await SharedPreferences.getInstance();
      return (prefs.getString(_prefsGeminiKey) ?? '').trim();
    } catch (_) {
      return '';
    }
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

  /// Direct online call to official Google Gemini API (gemini-2.0-flash) with systemInstruction.
  static Future<String?> _callGemini({
    required String prompt,
    required String systemInstruction,
    double temperature = 0.4,
    bool jsonOutput = false,
  }) async {
    final key = await _getGeminiKey();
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
              'system_instruction': {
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
          .timeout(const Duration(seconds: 20));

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

  /// Secondary online fallback (only used if no Gemini API key is configured).
  static Future<String?> _callOnlineFallback(
    String prompt, {
    required String systemInstruction,
    bool jsonMode = false,
  }) async {
    try {
      final combined = '$systemInstruction\n\n$prompt';
      final suffix = jsonMode ? '?json=true' : '';
      final uri = Uri.parse(
        'https://text.pollinations.ai/${Uri.encodeComponent(combined)}$suffix',
      );
      final res = await http.get(uri).timeout(const Duration(seconds: 20));
      if (res.statusCode == 200) {
        final text = utf8.decode(res.bodyBytes).trim();
        if (text.isNotEmpty) return text;
      }
    } catch (_) {}
    return null;
  }

  static const String _nutritionSystemInstruction = '''
أنت أخصائي تغذية سريري عربي خبير، تفهم المستخدم على فطرته وعفويته وبلهجته العراقية والعربية الطبيعية تماماً (مثل: "بيضة سلق وصمونة وشوربة عدس جفجير ونص"، "تمن ومرگة فاصوليا ماعون"، "استكان شاي"، "خاشوكة لبن").

قواعد صارمة جداً:
1. مبدأ الفطرة والعفوية: لا تطلب من المستخدم أبداً كتابة غرامات أو أوزان رسمية. قدّر الكميات الشعبية بدقة علمية عالية بالملي (مثال: صمونة عراقية ≈ 75-90غ، جفجير شوربة/مرقة ≈ 150-180مل، ماعون تمن متوسط ≈ 180-200غ مطبوخ، خاشوكة أكل ≈ 15غ، استكان شاي بدون سكر ≈ 2 سعرة، مع ملعقة سكر ≈ 20 سعرة).
2. التطابق الرياضي 100%: أرجع قائمة المكونات في حقل "items" حيث لكل مكون اسم وكمية مقدرة وسعراته (calories) والبروتين (protein) والكارب (carbs) والدهون (fat). ويجب أن يكون إجمالي السعرات في "calories" مساوياً بالضبط لمجموع أرقام calories داخل "items" دون أي فرق إطلاقاً.
3. أرجع JSON فقط دون أي نص خارجي بهذا الشكل:
{
  "name": "اسم مختصر وطبيعي للوجبة بالعربية",
  "items": [
    {"item": "اسم المكون مع الكمية التقديرية", "calories": 100, "protein": 5, "carbs": 12, "fat": 3}
  ],
  "calories": 100,
  "protein": 5,
  "carbs": 12,
  "fat": 3,
  "tip": "ملاحظة صحية لطيفة ومختصرة بروح طبيعية"
}
''';

  /// Live online clinical calorie & macro analysis across natural Arabic/Iraqi dialects.
  /// Mathematically guarantees total calories == sum of itemized breakdown.
  static Future<AiFoodResult> analyzeMealOnline(String query) async {
    final cleanQuery = query.trim();
    if (cleanQuery.isEmpty) {
      return const AiFoodResult(
        name: 'وجبة',
        calories: 0,
        protein: 0,
        carbs: 0,
        fat: 0,
        breakdown: 'اكتب اللي أكلته بطريقتك العفوية (مثلاً: بيضة سلق وصمونة وشوربة عدس جفجير ونص).',
        fromInternet: false,
      );
    }

    final prompt = 'الوجبة كما كتبها المستخدم بعفوية: $cleanQuery';

    final raw = await _callGemini(
          prompt: prompt,
          systemInstruction: _nutritionSystemInstruction,
          temperature: 0.15,
          jsonOutput: true,
        ) ??
        await _callOnlineFallback(
          prompt,
          systemInstruction: _nutritionSystemInstruction,
          jsonMode: true,
        );

    if (raw != null) {
      try {
        final start = raw.indexOf('{');
        final end = raw.lastIndexOf('}');
        if (start != -1 && end > start) {
          final data =
              jsonDecode(raw.substring(start, end + 1)) as Map<String, dynamic>;

          final itemsList = (data['items'] as List?) ?? const [];
          int sumCal = 0;
          int sumP = 0;
          int sumC = 0;
          int sumF = 0;
          final lines = <String>[];

          for (final entry in itemsList) {
            if (entry is Map) {
              final itemName = (entry['item'] ?? '').toString().trim();
              final ic = ((entry['calories'] as num?)?.round() ?? 0).clamp(0, 3500);
              final ip = ((entry['protein'] as num?)?.round() ?? 0).clamp(0, 300);
              final icb = ((entry['carbs'] as num?)?.round() ?? 0).clamp(0, 500);
              final ift = ((entry['fat'] as num?)?.round() ?? 0).clamp(0, 250);
              if (itemName.isNotEmpty && ic > 0) {
                sumCal += ic;
                sumP += ip;
                sumC += icb;
                sumF += ift;
                lines.add('• $itemName: $ic سعرة (بروتين ${ip}غ، كارب ${icb}غ، دهون ${ift}غ)');
              }
            }
          }

          // Guarantee 100% exact match between total and itemized sum!
          final finalCal = sumCal > 0
              ? sumCal
              : ((data['calories'] as num?)?.round() ?? 0).clamp(0, 3500);
          final finalP = sumP > 0
              ? sumP
              : ((data['protein'] as num?)?.round() ?? 0).clamp(0, 300);
          final finalC = sumC > 0
              ? sumC
              : ((data['carbs'] as num?)?.round() ?? 0).clamp(0, 500);
          final finalF = sumF > 0
              ? sumF
              : ((data['fat'] as num?)?.round() ?? 0).clamp(0, 250);

          if (finalCal > 0) {
            final tip = (data['tip'] ?? '').toString().trim();
            final buffer = StringBuffer();
            if (lines.isNotEmpty) {
              buffer.writeln('تفصيل السعرات (المجموع مطابق 100%):');
              for (final l in lines) {
                buffer.writeln(l);
              }
              buffer.writeln('المجموع الكلي: $finalCal سعرة');
            }
            if (tip.isNotEmpty) {
              if (buffer.isNotEmpty) buffer.writeln();
              buffer.write(tip);
            }
            return AiFoodResult(
              name: _cleanArabicText((data['name'] ?? cleanQuery).toString()),
              calories: finalCal,
              protein: finalP,
              carbs: finalC,
              fat: finalF,
              breakdown: _cleanArabicText(buffer.toString()),
              fromInternet: true,
            );
          }
        }
      } catch (_) {}
    }

    // Clear offline/error alert instead of silent fake numbers!
    return AiFoodResult(
      name: cleanQuery,
      calories: 0,
      protein: 0,
      carbs: 0,
      fat: 0,
      breakdown:
          '⚠️ تعذّر الاتصال بخدمة الذكاء الاصطناعي عبر الإنترنت حالياً.\nتأكد من اتصال الإنترنت وحاول مرة أخرى، ولن نعرض لك أي أرقام وهمية.',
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

  static const String _coachSystemInstruction = '''
أنت كابتن لياقة وأخصائي تغذية بشري ودود وذكي في تطبيق "برنامج رياضي صحي" (تصميم وتطوير م. هيثم طاهر حبيب).
تفاعل مع المستخدم بروح بشرية طبيعية ومرنة، وافهمه على فطرته وعفويته وبلهجته الطبيعية (سواء عراقية أو عربية عامة) دون تكلف أو ردود آلية جامدة أو مكررة.
لا تطلب منه أبداً كتابة غرامات أو أرقام رسمية إذا حكى بعفوية (مثل صمونة، جفجير، استكان، ماعون، خاشوكة).
تجنب رموز النجمات وعلامات الماركداون المبعثرة، واجعل جوابك مرتباً وسهلاً للقراءة وواقعياً ومفيداً جداً حسب بيانات المستخدم وسياق كلامه.
''';

  /// Live online AI Coach with natural human-like Arabic/Iraqi interaction.
  static Future<String> askCoach({
    required String prompt,
    required String contextSummary,
  }) async {
    final fullPrompt =
        'بيانات المستخدم الحالية: $contextSummary\nكلام المستخدم: $prompt';

    final live = await _callGemini(
          prompt: fullPrompt,
          systemInstruction: _coachSystemInstruction,
          temperature: 0.7,
        ) ??
        await _callOnlineFallback(
          fullPrompt,
          systemInstruction: _coachSystemInstruction,
        );

    if (live != null && live.trim().isNotEmpty) {
      return _cleanArabicText(live);
    }
    return '⚠️ تعذّر الاتصال بالمساعد الذكي حالياً بسبب انقطاع الإنترنت أو تعذّر الوصول للخدمة.\nتأكد من اتصال الإنترنت وحاول مرة ثانية.';
  }
}
