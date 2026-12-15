enum TranslationDirection {
  enToJa,
  jaToEn;

  String get sourceLabel => this == enToJa ? 'English' : 'Japanese';
  String get targetLabel => this == enToJa ? 'Japanese' : 'English';
  String get sourceLocaleId => this == enToJa ? 'en-US' : 'ja-JP';
  String get targetLanguageCode => this == enToJa ? 'ja' : 'en';

  TranslationDirection get swapped => this == enToJa ? jaToEn : enToJa;
}

/// Casual Japanese is intentionally unrepresentable in the domain model.
enum PolitenessLevel {
  polite,
  formalKeigo;

  String get shortLabel => this == polite ? 'Polite' : 'Keigo';
  String get japaneseTag => this == polite ? '丁寧' : '敬語';
  String get description => this == polite
      ? 'Standard polite です・ます speech for daily respect'
      : 'Elevated formal 敬語 speech for elders, hospitality, and business';
}

enum TranslationSourceEngine {
  bundledLexicon,
  localLlm,
  mlKitOnDevice,
  offlineDirect;

  String get label => switch (this) {
    bundledLexicon => 'Local Lexicon',
    localLlm => 'Qwen2.5 Local LLM',
    mlKitOnDevice => 'On-Device ML',
    offlineDirect => 'Local Direct',
  };
}

class JapaneseReading {
  const JapaneseReading({
    required this.kanjiText,
    required this.hiraganaText,
    required this.romajiText,
    required this.ttsKanaText,
  });

  final String kanjiText;
  final String hiraganaText;
  final String romajiText;
  final String ttsKanaText;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JapaneseReading &&
          kanjiText == other.kanjiText &&
          hiraganaText == other.hiraganaText &&
          romajiText == other.romajiText &&
          ttsKanaText == other.ttsKanaText;

  @override
  int get hashCode =>
      Object.hash(kanjiText, hiraganaText, romajiText, ttsKanaText);
}

class TranslationResult {
  const TranslationResult({
    required this.direction,
    required this.politenessLevel,
    required this.sourceText,
    required this.outputText,
    required this.sourceEngine,
    this.japaneseReading,
    this.politenessEnforced = false,
  });

  final TranslationDirection direction;
  final PolitenessLevel politenessLevel;
  final String sourceText;
  final String outputText;
  final TranslationSourceEngine sourceEngine;
  final JapaneseReading? japaneseReading;
  final bool politenessEnforced;
}

class TranslationHistoryItem {
  const TranslationHistoryItem({
    this.id,
    required this.direction,
    required this.politenessLevel,
    required this.sourceText,
    required this.outputText,
    this.kanjiText,
    this.hiraganaText,
    this.romajiText,
    required this.isSaved,
    required this.createdAt,
  });

  final int? id;
  final TranslationDirection direction;
  final PolitenessLevel politenessLevel;
  final String sourceText;
  final String outputText;
  final String? kanjiText;
  final String? hiraganaText;
  final String? romajiText;
  final bool isSaved;
  final DateTime createdAt;

  TranslationHistoryItem copyWith({
    int? id,
    bool? isSaved,
  }) {
    return TranslationHistoryItem(
      id: id ?? this.id,
      direction: direction,
      politenessLevel: politenessLevel,
      sourceText: sourceText,
      outputText: outputText,
      kanjiText: kanjiText,
      hiraganaText: hiraganaText,
      romajiText: romajiText,
      isSaved: isSaved ?? this.isSaved,
      createdAt: createdAt,
    );
  }
}

class OfflineEngineStatus {
  const OfflineEngineStatus({
    required this.kokoroVoiceReady,
    required this.kokoroExtracting,
    required this.activeVoiceLabel,
    required this.kuromojiReady,
    required this.lexiconPhraseCount,
    required this.mlKitModelCached,
    required this.onDeviceSpeechReady,
    this.localLlmReady = false,
    this.localLlmDownloading = false,
    this.localLlmDownloadProgress = 0.0,
    this.fastVoiceMode = true,
  });

  final bool kokoroVoiceReady;
  final bool kokoroExtracting;
  final String activeVoiceLabel;
  final bool kuromojiReady;
  final int lexiconPhraseCount;
  final bool mlKitModelCached;
  final bool onDeviceSpeechReady;
  final bool localLlmReady;
  final bool localLlmDownloading;
  final double localLlmDownloadProgress;
  final bool fastVoiceMode;

  OfflineEngineStatus copyWith({
    bool? kokoroVoiceReady,
    bool? kokoroExtracting,
    String? activeVoiceLabel,
    bool? kuromojiReady,
    int? lexiconPhraseCount,
    bool? mlKitModelCached,
    bool? onDeviceSpeechReady,
    bool? localLlmReady,
    bool? localLlmDownloading,
    double? localLlmDownloadProgress,
    bool? fastVoiceMode,
  }) {
    return OfflineEngineStatus(
      kokoroVoiceReady: kokoroVoiceReady ?? this.kokoroVoiceReady,
      kokoroExtracting: kokoroExtracting ?? this.kokoroExtracting,
      activeVoiceLabel: activeVoiceLabel ?? this.activeVoiceLabel,
      kuromojiReady: kuromojiReady ?? this.kuromojiReady,
      lexiconPhraseCount: lexiconPhraseCount ?? this.lexiconPhraseCount,
      mlKitModelCached: mlKitModelCached ?? this.mlKitModelCached,
      onDeviceSpeechReady: onDeviceSpeechReady ?? this.onDeviceSpeechReady,
      localLlmReady: localLlmReady ?? this.localLlmReady,
      localLlmDownloading: localLlmDownloading ?? this.localLlmDownloading,
      localLlmDownloadProgress:
          localLlmDownloadProgress ?? this.localLlmDownloadProgress,
      fastVoiceMode: fastVoiceMode ?? this.fastVoiceMode,
    );
  }
}

sealed class InterpreterStatus {
  const InterpreterStatus();
}

final class InterpreterIdle extends InterpreterStatus {
  const InterpreterIdle();
}

final class InterpreterListening extends InterpreterStatus {
  const InterpreterListening({
    required this.partialTranscript,
    required this.soundLevel,
  });

  final String partialTranscript;
  final double soundLevel;
}

final class InterpreterTranslating extends InterpreterStatus {
  const InterpreterTranslating();
}

final class InterpreterSpeaking extends InterpreterStatus {
  const InterpreterSpeaking({
    required this.speed,
    required this.engineLabel,
    this.progress = 0.0,
  });

  final double speed;
  final String engineLabel;
  final double progress;
}

final class InterpreterError extends InterpreterStatus {
  const InterpreterError(this.message);

  final String message;
}
