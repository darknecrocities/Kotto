import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/data/speech/on_device_speech_service.dart';
import 'package:kotto/data/storage/translation_database.dart';
import 'package:kotto/data/translation/local_translation_service.dart';
import 'package:kotto/data/tts/kokoro_voice_service.dart';
import 'package:kotto/domain/models/translation_models.dart';
import 'package:kotto/domain/services/bundled_lexicon_translator.dart';
import 'package:kotto/domain/services/japanese_morph_tokenizer.dart';
import 'package:kotto/domain/services/japanese_politeness_engine.dart';
import 'package:kotto/domain/services/japanese_reading_engine.dart';
import 'package:kotto/main.dart';
import 'package:kotto/presentation/controllers/interpreter_controller.dart';
import 'package:kotto/presentation/widgets/animated_word_readout.dart';

class _TestTranslationStore implements TranslationStore {
  final List<TranslationHistoryItem> _items = [];
  int _nextId = 1;

  @override
  Future<TranslationHistoryItem> insert(TranslationResult result) async {
    final item = TranslationHistoryItem(
      id: _nextId++,
      direction: result.direction,
      politenessLevel: result.politenessLevel,
      sourceText: result.sourceText,
      outputText: result.outputText,
      kanjiText: result.japaneseReading?.kanjiText,
      hiraganaText: result.japaneseReading?.hiraganaText,
      romajiText: result.japaneseReading?.romajiText,
      isSaved: false,
      createdAt: DateTime.now(),
    );
    _items.insert(0, item);
    return item;
  }

  @override
  Future<List<TranslationHistoryItem>> fetchRecent({
    String? query,
    int limit = 60,
  }) async {
    return List<TranslationHistoryItem>.from(_items.take(limit));
  }

  @override
  Future<List<TranslationHistoryItem>> fetchSaved({
    String? query,
    int limit = 100,
  }) async {
    return _items.where((i) => i.isSaved).take(limit).toList();
  }

  @override
  Future<void> setSaved(int id, bool isSaved) async {
    final idx = _items.indexWhere((i) => i.id == id);
    if (idx != -1) {
      _items[idx] = _items[idx].copyWith(isSaved: isSaved);
    }
  }

  @override
  Future<void> deleteById(int id) async {
    _items.removeWhere((i) => i.id == id);
  }

  @override
  Future<void> clearUnsaved() async {
    _items.removeWhere((i) => !i.isSaved);
  }

  @override
  Future<void> close() async {}
}

class _TestVoiceEngine implements KottoVoiceEngine {
  final List<(String, double)> spokenCalls = [];

  @override
  bool get isKokoroReady => true;

  @override
  bool get isExtracting => false;

  @override
  bool get fastVoiceMode => true;

  @override
  void setFastVoiceMode(bool enabled) {}

  @override
  String get activeVoiceLabel => 'Kokoro Neural Male (Kumo)';

  @override
  Future<void> initialize({VoidCallback? onStatusChanged}) async {}

  @override
  Future<void> speakJapanese({
    required String ttsKanaText,
    required String displayText,
    required double speed,
    required ValueChanged<double> onProgress,
    required VoidCallback onComplete,
  }) async {
    spokenCalls.add((ttsKanaText, speed));
    onProgress(0.5);
    onComplete();
  }

  @override
  Future<void> speakEnglish({
    required String text,
    required double speed,
    required ValueChanged<double> onProgress,
    required VoidCallback onComplete,
  }) async {
    spokenCalls.add((text, speed));
    onProgress(0.5);
    onComplete();
  }

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {}
}

class _TestSpeechEngine implements KottoSpeechEngine {
  @override
  bool get isAvailable => true;

  @override
  Future<bool> initialize() async => true;

  @override
  Future<void> startListening({
    required TranslationDirection direction,
    required void Function(String words, bool isFinal) onResult,
    required void Function(double normalizedLevel) onSoundLevel,
    required void Function(String message) onError,
    required VoidCallback onDone,
  }) async {}

  @override
  Future<void> stop() async {}
}

class _PureLocalTranslator implements KottoTranslator {
  _PureLocalTranslator(this._lexicon, this._politeness, this._reading);

  final BundledLexiconTranslator _lexicon;
  final JapanesePolitenessEngine _politeness;
  final JapaneseReadingEngine _reading;

  @override
  bool get kuromojiReady => _reading.isReady;

  @override
  int get lexiconPhraseCount => _lexicon.phraseCount;

  @override
  bool get mlKitModelCached => true;

  @override
  bool get localLlmReady => false;

  @override
  bool get localLlmDownloading => false;

  @override
  double get localLlmDownloadProgress => 0.0;

  @override
  Future<bool> downloadLocalLlmPack({
    required ValueChanged<double> onProgress,
  }) async =>
      false;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> checkMlKitLocalCache() async => true;

  @override
  Future<bool> syncMlKitOfflineModels() async => true;

  @override
  Future<TranslationResult> translate({
    required String input,
    required TranslationDirection direction,
    required PolitenessLevel politenessLevel,
  }) async {
    final raw = _lexicon.translate(
          input: input,
          direction: direction,
          politenessLevel: politenessLevel,
        ) ??
        input;
    if (direction == TranslationDirection.enToJa) {
      final polite = _politeness.enforce(raw, politenessLevel);
      return TranslationResult(
        direction: direction,
        politenessLevel: politenessLevel,
        sourceText: input,
        outputText: polite,
        sourceEngine: TranslationSourceEngine.bundledLexicon,
        politenessEnforced: true,
        japaneseReading: _reading.analyze(polite),
      );
    }
    return TranslationResult(
      direction: direction,
      politenessLevel: politenessLevel,
      sourceText: input,
      outputText: raw,
      sourceEngine: TranslationSourceEngine.bundledLexicon,
      japaneseReading: _reading.analyze(input),
    );
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  late JapaneseMorphTokenizer tokenizer;
  late BundledLexiconTranslator lexicon;

  setUpAll(() async {
    tokenizer = await JapaneseMorphTokenizer.build();
    lexicon = BundledLexiconTranslator()
      ..loadFromJsonString(
        File('assets/data/polite_lexicon.json').readAsStringSync(),
      );
  });

  InterpreterController createController(_TestVoiceEngine voice) {
    return InterpreterController(
      translator: _PureLocalTranslator(
        lexicon,
        JapanesePolitenessEngine(tokenizer: tokenizer),
        JapaneseReadingEngine(tokenizer: tokenizer),
      ),
      voiceEngine: voice,
      speechEngine: _TestSpeechEngine(),
      database: _TestTranslationStore(),
    );
  }

  testWidgets('translates offline, displays Romaji & Hiragana, upgrades to Keigo, and triggers Slow 0.75x', (tester) async {
    final voice = _TestVoiceEngine();
    final controller = createController(voice);
    addTearDown(controller.dispose);

    await tester.pumpWidget(KottoApp(controllerOverride: controller));
    await tester.pumpAndSettle();

    expect(find.text('Kotto'), findsOneWidget);
    expect(find.text('Polite · 丁寧'), findsOneWidget);
    expect(find.text('Keigo · 敬語'), findsOneWidget);
    expect(find.text('You · EN'), findsOneWidget);
    expect(find.text('Them · JP'), findsOneWidget);
    expect(find.text('Continuous'), findsOneWidget);

    // Toggle Continuous conversation mode
    await tester.tap(find.text('Continuous'));
    await tester.pumpAndSettle();
    expect(find.text('Continuous On'), findsOneWidget);
    await tester.tap(find.text('Continuous On'));
    await tester.pumpAndSettle();

    // Tap offline starter phrase (scroll into view on shorter test screens)
    final starterFinder = find.text('Excuse me, where is the station?');
    await tester.ensureVisible(starterFinder);
    await tester.pumpAndSettle();
    await tester.tap(starterFinder);
    await tester.runAsync(() async {
      for (var i = 0; i < 40 && voice.spokenCalls.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
    });
    await tester.pumpAndSettle();

    expect(controller.status, isNot(isA<InterpreterError>()),
        reason: 'Unexpected error: ${controller.status}');
    expect(find.text('READ ALOUD · ROMAJI'), findsOneWidget);
    expect(find.text('HIRAGANA · ひらがな'), findsOneWidget);
    expect(find.text('Sumimasen,'), findsOneWidget);
    expect(find.text('eki'), findsOneWidget);
    expect(find.text('えき'), findsOneWidget);
    expect(voice.spokenCalls, isNotEmpty);
    expect(voice.spokenCalls.last.$2, 1.0);

    // Verify mora-timed word highlight windows map progress accurately
    final windows = computeMoraWordWindows(['すみません、', 'えき', 'は', 'どこ', 'です', 'か？']);
    expect(activeWordIndexForProgress(windows, 0.05), 0);
    expect(activeWordIndexForProgress(windows, 0.99), 5);

    // Trigger Slow 0.75x replay
    final slowFinder = find.text('Slow 0.75x');
    await tester.ensureVisible(slowFinder);
    await tester.pumpAndSettle();
    await tester.tap(slowFinder);
    await tester.pumpAndSettle();
    expect(voice.spokenCalls.last.$2, 0.75);

    // Upgrade to Formal Keigo
    final keigoFinder = find.text('Keigo · 敬語');
    await tester.ensureVisible(keigoFinder);
    await tester.pumpAndSettle();
    await tester.tap(keigoFinder);
    await tester.runAsync(() async {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    });
    await tester.pumpAndSettle();
    expect(find.textContaining('どちら'), findsAtLeastNWidgets(1));
  });

  testWidgets('renders cleanly across Compact (375px), Tablet (768px), Expanded (1024px) and 2.0x text scale', (tester) async {
    final viewports = [
      (const Size(375, 812), 1.0),
      (const Size(375, 812), 2.0),
      (const Size(768, 1024), 1.0),
      (const Size(1024, 768), 1.0),
    ];

    for (final (size, scale) in viewports) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final voice = _TestVoiceEngine();
      final controller = createController(voice);
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: size,
            textScaler: TextScaler.linear(scale),
          ),
          child: KottoApp(controllerOverride: controller),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
