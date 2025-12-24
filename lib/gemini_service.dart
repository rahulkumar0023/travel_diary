import 'dart:convert';

import 'package:google_generative_ai/google_generative_ai.dart';

import 'models.dart';

class GeminiService {
  GeminiService({required this.apiKey});

  final String apiKey;

  bool get hasKey => apiKey.isNotEmpty;

  Future<AnalyzeResult> analyzeEntry(String text) async {
    if (text.trim().isEmpty) {
      return AnalyzeResult(
        title: 'Daily Journal',
        insight: 'Write a bit more to get insights.',
        sentimentScore: 5,
        suggestedMood: Mood.neutral,
      );
    }

    if (!hasKey) {
      return _fallback(text);
    }

    try {
      final model = GenerativeModel(
        model: 'gemini-2.0-flash',
        apiKey: apiKey,
        generationConfig: GenerationConfig(
          responseMimeType: 'application/json',
        ),
      );

      final response = await model.generateContent([
        Content.text('''
Analyze this diary entry: "$text"
Return JSON with keys: 
- title (5 words max)
- insight (one supportive sentence)
- sentimentScore (number 1-10)
- suggestedMood (one of Amazing, Good, Neutral, Bad, Awful)
'''),
      ]);

      final parsed = _tryParseJson(response.text);
      if (parsed != null) {
        return AnalyzeResult(
          title: parsed['title'] as String? ?? 'Daily Journal',
          insight:
              parsed['insight'] as String? ??
              'Keep writing to understand yourself better.',
          sentimentScore: (parsed['sentimentScore'] as num?)?.toDouble() ?? 5.0,
          suggestedMood: MoodDisplay.fromLabel(
            parsed['suggestedMood'] as String? ?? 'Neutral',
          ),
        );
      }
    } catch (_) {
      // Ignore and return fallback below.
    }

    return _fallback(text);
  }

  Future<DayAnalysis> analyzeDay(List<DiaryEntry> entries) async {
    if (entries.isEmpty) {
      return DayAnalysis(
        summary: 'No entries today yet.',
        overallMood: Mood.neutral,
        advice: 'Try adding a quick note about your day.',
      );
    }

    if (!hasKey) {
      final mood =
          entries.map((e) => e.mood.score).fold<int>(0, (a, b) => a + b) /
                  entries.length >
              3
          ? Mood.good
          : Mood.neutral;
      return DayAnalysis(
        summary: 'AI is offline, showing a lightweight summary.',
        overallMood: mood,
        advice: 'Add your API key to get personalized reflections.',
      );
    }

    final combined = entries
        .map(
          (e) =>
              '[${e.timestamp.toIso8601String()}] Mood:${e.mood.label} ${e.content}',
        )
        .join('\n');

    try {
      final model = GenerativeModel(
        model: 'gemini-2.0-flash',
        apiKey: apiKey,
        generationConfig: GenerationConfig(
          responseMimeType: 'application/json',
        ),
      );
      final response = await model.generateContent([
        Content.text('''
Analyze this full day of journal entries and respond in JSON with:
- summary (one paragraph)
- overallMood (Amazing, Good, Neutral, Bad, Awful)
- advice (one actionable tip for tomorrow)

Entries:
$combined
'''),
      ]);

      final parsed = _tryParseJson(response.text);
      if (parsed != null) {
        return DayAnalysis(
          summary: parsed['summary'] as String? ?? 'Summary unavailable.',
          overallMood: MoodDisplay.fromLabel(
            parsed['overallMood'] as String? ?? 'Neutral',
          ),
          advice:
              parsed['advice'] as String? ?? 'Keep going, one step at a time.',
        );
      }
    } catch (_) {
      // Fall through to offline summary.
    }

    return DayAnalysis(
      summary: 'Unable to analyze today right now.',
      overallMood: Mood.neutral,
      advice: 'Try again later.',
    );
  }

  Future<String?> deepReflect(String text) async {
    if (text.trim().isEmpty) return null;
    if (!hasKey) {
      return 'AI reflection unavailable without an API key.';
    }

    // Prefer a richer model first, then fall back to a lighter model if needed.
    try {
      final model = GenerativeModel(
        model: 'gemini-2.0-pro-exp-02-05',
        apiKey: apiKey,
      );
      final response = await model.generateContent([
        Content.text('''
You are an empathetic mentor. Read the diary entry below and respond with a short, thoughtful reflection (2-3 sentences) that surfaces emotions and offers a reframing.

$text
'''),
      ]);

      if ((response.text ?? '').trim().isNotEmpty) {
        return response.text;
      }
    } catch (_) {
      // Swallow and attempt a lighter model below.
    }

    try {
      final model = GenerativeModel(
        model: 'gemini-2.0-flash',
        apiKey: apiKey,
      );
      final response = await model.generateContent([
        Content.text('''
Act as an empathetic journal coach. Give a short reflection (2-3 sentences) that surfaces emotions and offers a supportive reframe.

$text
'''),
      ]);

      if ((response.text ?? '').trim().isNotEmpty) {
        return response.text;
      }
    } catch (_) {
      return null;
    }

    return null;
  }

  AnalyzeResult _fallback(String text) {
    final trimmed = text.trim();
    final title = trimmed.isEmpty
        ? 'Daily Journal'
        : trimmed.split(' ').take(5).join(' ');
    return AnalyzeResult(
      title: title,
      insight: 'AI is offline. Add an API key to enable insights.',
      sentimentScore: 5,
      suggestedMood: Mood.neutral,
    );
  }

  Map<String, dynamic>? _tryParseJson(String? text) {
    if (text == null) return null;
    try {
      return jsonDecode(text) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }
}
