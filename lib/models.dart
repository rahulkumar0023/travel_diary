import 'package:flutter/material.dart';

enum Mood { amazing, good, neutral, bad, awful }

extension MoodDisplay on Mood {
  String get label {
    switch (this) {
      case Mood.amazing:
        return 'Amazing';
      case Mood.good:
        return 'Good';
      case Mood.neutral:
        return 'Neutral';
      case Mood.bad:
        return 'Bad';
      case Mood.awful:
        return 'Awful';
    }
  }

  String get emoji {
    switch (this) {
      case Mood.amazing:
        return '🤩';
      case Mood.good:
        return '🙂';
      case Mood.neutral:
        return '😐';
      case Mood.bad:
        return '😔';
      case Mood.awful:
        return '😫';
    }
  }

  Color get color {
    switch (this) {
      case Mood.amazing:
        return Colors.green.shade400;
      case Mood.good:
        return Colors.blue.shade400;
      case Mood.neutral:
        return Colors.grey.shade500;
      case Mood.bad:
        return Colors.orange.shade400;
      case Mood.awful:
        return Colors.red.shade500;
    }
  }

  int get score {
    switch (this) {
      case Mood.amazing:
        return 5;
      case Mood.good:
        return 4;
      case Mood.neutral:
        return 3;
      case Mood.bad:
        return 2;
      case Mood.awful:
        return 1;
    }
  }

  static Mood fromLabel(String value) {
    switch (value) {
      case 'Amazing':
        return Mood.amazing;
      case 'Good':
        return Mood.good;
      case 'Bad':
        return Mood.bad;
      case 'Awful':
        return Mood.awful;
      default:
        return Mood.neutral;
    }
  }
}

class DiaryEntry {
  DiaryEntry({
    required this.id,
    required this.timestamp,
    required this.content,
    required this.mood,
    required this.title,
    this.aiInsight,
    this.sentimentScore,
    this.tags = const [],
  });

  final String id;
  final DateTime timestamp;
  final String content;
  final Mood mood;
  final String title;
  final String? aiInsight;
  final double? sentimentScore;
  final List<String> tags;

  factory DiaryEntry.fromJson(Map<String, dynamic> json) {
    return DiaryEntry(
      id: json['id'] as String,
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        json['timestamp'] as int? ?? 0,
      ),
      content: json['content'] as String? ?? '',
      mood: MoodDisplay.fromLabel(json['mood'] as String? ?? 'Neutral'),
      title: json['title'] as String? ?? 'Daily Journal',
      aiInsight: json['aiInsight'] as String?,
      sentimentScore: (json['sentimentScore'] as num?)?.toDouble(),
      tags:
          (json['tags'] as List<dynamic>?)
              ?.map((e) => e as String)
              .toList(growable: false) ??
          const [],
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'timestamp': timestamp.millisecondsSinceEpoch,
      'content': content,
      'mood': mood.label,
      'title': title,
      'aiInsight': aiInsight,
      'sentimentScore': sentimentScore,
      'tags': tags,
    };
  }

  DiaryEntry copyWith({
    String? aiInsight,
    double? sentimentScore,
    Mood? mood,
    String? title,
    List<String>? tags,
  }) {
    return DiaryEntry(
      id: id,
      timestamp: timestamp,
      content: content,
      mood: mood ?? this.mood,
      title: title ?? this.title,
      aiInsight: aiInsight ?? this.aiInsight,
      sentimentScore: sentimentScore ?? this.sentimentScore,
      tags: tags ?? this.tags,
    );
  }
}

enum ViewMode { write, history, stats, settings }

class AppConfig {
  AppConfig({
    required this.isSetup,
    required this.pin,
    required this.biometricsEnabled,
    required this.cloudSyncEnabled,
    required this.themeMode,
  });

  final bool isSetup;
  final String? pin;
  final bool biometricsEnabled;
  final bool cloudSyncEnabled;
  final ThemeMode themeMode;

  factory AppConfig.initial() => AppConfig(
    isSetup: false,
    pin: null,
    biometricsEnabled: false,
    cloudSyncEnabled: false,
    themeMode: ThemeMode.system,
  );

  factory AppConfig.fromJson(Map<String, dynamic>? json) {
    if (json == null) return AppConfig.initial();
    ThemeMode theme;
    switch (json['theme'] as String? ?? 'system') {
      case 'light':
        theme = ThemeMode.light;
        break;
      case 'dark':
        theme = ThemeMode.dark;
        break;
      default:
        theme = ThemeMode.system;
    }

    return AppConfig(
      isSetup: json['isSetup'] as bool? ?? false,
      pin: json['pin'] as String?,
      biometricsEnabled: json['biometricsEnabled'] as bool? ?? false,
      cloudSyncEnabled: json['cloudSyncEnabled'] as bool? ?? false,
      themeMode: theme,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'isSetup': isSetup,
      'pin': pin,
      'biometricsEnabled': biometricsEnabled,
      'cloudSyncEnabled': cloudSyncEnabled,
      'theme': switch (themeMode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        _ => 'system',
      },
    };
  }

  AppConfig copyWith({
    bool? isSetup,
    String? pin,
    bool? biometricsEnabled,
    bool? cloudSyncEnabled,
    ThemeMode? themeMode,
  }) {
    return AppConfig(
      isSetup: isSetup ?? this.isSetup,
      pin: pin ?? this.pin,
      biometricsEnabled: biometricsEnabled ?? this.biometricsEnabled,
      cloudSyncEnabled: cloudSyncEnabled ?? this.cloudSyncEnabled,
      themeMode: themeMode ?? this.themeMode,
    );
  }
}

class AnalyzeResult {
  AnalyzeResult({
    required this.title,
    required this.insight,
    required this.sentimentScore,
    required this.suggestedMood,
  });

  final String title;
  final String insight;
  final double sentimentScore;
  final Mood suggestedMood;
}

class DayAnalysis {
  DayAnalysis({
    required this.summary,
    required this.overallMood,
    required this.advice,
  });

  final String summary;
  final Mood overallMood;
  final String advice;
}
