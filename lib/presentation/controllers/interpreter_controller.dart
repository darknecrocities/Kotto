import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../data/speech/on_device_speech_service.dart';
import '../../data/storage/translation_database.dart';
import '../../data/translation/local_translation_service.dart';
import '../../data/tts/kokoro_voice_service.dart';
import '../../domain/models/translation_models.dart';

/// Declarative state controller for Kotto's live offline interpreter.
class InterpreterController extends ChangeNotifier {
  InterpreterController({
    required KottoTranslator translator,
    required KottoVoiceEngine voiceEngine,
    required KottoSpeechEngine speechEngine,
    required TranslationStore database,
  })  : _translator = translator,
        _voiceEngine = voiceEngine,
        _speechEngine = speechEngine,
        _database = database;

  final KottoTranslator _translator;
  final KottoVoiceEngine _voiceEngine;
  final KottoSpeechEngine _speechEngine;
  final TranslationStore _database;

  TranslationDirection _direction = TranslationDirection.enToJa;
  PolitenessLevel _politenessLevel = PolitenessLevel.polite;
  InterpreterStatus _status = const InterpreterIdle();
  TranslationResult? _currentResult;
  int? _currentHistoryId;
  bool _isCurrentSaved = false;
  bool _autoSpeak = true;
  bool _continuousMode = false;
  bool _textMode = false;
  bool _syncingMlKit = false;
  Timer? _continuousNextTimer;

  List<TranslationHistoryItem> _recentHistory = const [];
  List<TranslationHistoryItem> _savedPhrases = const [];

  TranslationDirection get direction => _direction;
  PolitenessLevel get politenessLevel => _politenessLevel;
  InterpreterStatus get status => _status;
  TranslationResult? get currentResult => _currentResult;
  bool get isCurrentSaved => _isCurrentSaved;
  bool get autoSpeak => _autoSpeak;
  bool get continuousMode => _continuousMode;
  bool get textMode => _textMode;
  bool get syncingMlKit => _syncingMlKit;
  List<TranslationHistoryItem> get recentHistory => _recentHistory;
  List<TranslationHistoryItem> get savedPhrases => _savedPhrases;

  OfflineEngineStatus get engineStatus => OfflineEngineStatus(
        kokoroVoiceReady: _voiceEngine.isKokoroReady,
        kokoroExtracting: _voiceEngine.isExtracting,
        activeVoiceLabel: _voiceEngine.activeVoiceLabel,
        kuromojiReady: _translator.kuromojiReady,
        lexiconPhraseCount: _translator.lexiconPhraseCount,
        mlKitModelCached: _translator.mlKitModelCached,
        onDeviceSpeechReady: _speechEngine.isAvailable,
        localLlmReady: _translator.localLlmReady,
        localLlmDownloading: _translator.localLlmDownloading,
        localLlmDownloadProgress: _translator.localLlmDownloadProgress,
        fastVoiceMode: _voiceEngine.fastVoiceMode,
      );

  Future<void> initialize() async {
    await _translator.initialize();
    await _refreshHistory();
    notifyListeners();

    // Unpack & warm persistent Kokoro TTS + Whisper ASR without blocking first frame.
    // Microphone permission is requested lazily only when the user taps a mic button.
    _voiceEngine.initialize(onStatusChanged: notifyListeners);
    _speechEngine.initialize().then((_) => notifyListeners());
    if (!_translator.mlKitModelCached) {
      syncMlKitPackLocally();
    }
  }

  void toggleDirection() {
    _stopActiveOperations();
    _direction = _direction.swapped;
    _currentResult = null;
    _currentHistoryId = null;
    _isCurrentSaved = false;
    notifyListeners();
  }

  Future<void> setPolitenessLevel(PolitenessLevel level) async {
    if (_politenessLevel == level) return;
    _politenessLevel = level;
    notifyListeners();

    final existing = _currentResult;
    if (existing != null &&
        _direction == TranslationDirection.enToJa &&
        existing.sourceText.isNotEmpty) {
      await translateText(existing.sourceText, saveToHistory: false);
    }
  }

  void toggleAutoSpeak() {
    _autoSpeak = !_autoSpeak;
    notifyListeners();
  }

  void toggleContinuousMode() {
    _continuousMode = !_continuousMode;
    if (!_continuousMode) {
      _continuousNextTimer?.cancel();
      _continuousNextTimer = null;
    } else if (!_autoSpeak) {
      _autoSpeak = true;
    }
    notifyListeners();
  }

  /// One-tap dual-speaker switch: immediately stops any current speaker,
  /// flips to [speakerDirection] (EN->JP for You, JP->EN for Them), and starts recording.
  Future<void> speakAs(TranslationDirection speakerDirection) async {
    _continuousNextTimer?.cancel();
    if (_status is InterpreterListening && _direction == speakerDirection) {
      await toggleListening();
      return;
    }
    if (_status is InterpreterListening) {
      await _speechEngine.stop();
    }
    _direction = speakerDirection;
    _status = const InterpreterIdle();
    notifyListeners();
    await toggleListening();
  }

  void setTextMode(bool enabled) {
    if (_textMode == enabled) return;
    if (enabled && _status is InterpreterListening) {
      _speechEngine.stop();
      _status = const InterpreterIdle();
    }
    _textMode = enabled;
    notifyListeners();
  }

  Future<void> toggleListening() async {
    if (_status is InterpreterListening) {
      await _speechEngine.stop();
      return;
    }

    await _voiceEngine.stop();
    _textMode = false;
    _status = const InterpreterListening(partialTranscript: '', soundLevel: 0);
    notifyListeners();

    await _speechEngine.startListening(
      direction: _direction,
      onSoundLevel: (level) {
        final current = _status;
        if (current is InterpreterListening) {
          _status = InterpreterListening(
            partialTranscript: current.partialTranscript,
            soundLevel: level,
          );
          notifyListeners();
        }
      },
      onResult: (words, isFinal) async {
        if (isFinal) {
          await _speechEngine.stop();
          if (words.trim().isNotEmpty) {
            await translateText(words);
          } else {
            _status = const InterpreterIdle();
            notifyListeners();
          }
        } else {
          final current = _status;
          final level = current is InterpreterListening ? current.soundLevel : 0.2;
          _status = InterpreterListening(
            partialTranscript: words,
            soundLevel: level,
          );
          notifyListeners();
        }
      },
      onError: (message) {
        _status = InterpreterError(message);
        notifyListeners();
      },
      onDone: () async {
        final current = _status;
        if (current is InterpreterListening) {
          final captured = current.partialTranscript.trim();
          _status = const InterpreterIdle();
          notifyListeners();
          if (captured.isNotEmpty) {
            await translateText(captured);
          }
        }
      },
    );
  }

  Future<void> translateText(
    String input, {
    bool saveToHistory = true,
  }) async {
    final cleaned = input.trim();
    if (cleaned.isEmpty) return;

    await _voiceEngine.stop();
    _status = const InterpreterTranslating();
    notifyListeners();

    try {
      final result = await _translator.translate(
        input: cleaned,
        direction: _direction,
        politenessLevel: _politenessLevel,
      );
      _currentResult = result;
      _status = const InterpreterIdle();
      notifyListeners();

      // Persist history in background so TTS starts immediately with zero DB latency.
      if (saveToHistory) {
        unawaited(_persistHistoryInBackground(result));
      }

      if (_autoSpeak) {
        await speakCurrent(speed: 1.0, triggerContinuousNext: true);
      } else if (_continuousMode) {
        _scheduleContinuousHandoff();
      }
    } catch (e) {
      _status = InterpreterError(
        e is StateError ? e.message : 'Unable to translate locally: $e',
      );
      notifyListeners();
    }
  }

  Future<void> speakCurrent({
    double speed = 1.0,
    bool triggerContinuousNext = false,
  }) async {
    final result = _currentResult;
    if (result == null || result.outputText.isEmpty) return;

    _continuousNextTimer?.cancel();
    _status = InterpreterSpeaking(
      speed: speed,
      engineLabel: _voiceEngine.activeVoiceLabel,
      progress: 0.0,
    );
    notifyListeners();

    void handleProgress(double progress) {
      final current = _status;
      if (current is InterpreterSpeaking) {
        _status = InterpreterSpeaking(
          speed: current.speed,
          engineLabel: current.engineLabel,
          progress: progress,
        );
        notifyListeners();
      }
    }

    void handleComplete() {
      if (_status is InterpreterSpeaking) {
        _status = const InterpreterIdle();
        notifyListeners();
        if (triggerContinuousNext && _continuousMode) {
          _scheduleContinuousHandoff();
        }
      }
    }

    if (result.direction == TranslationDirection.enToJa) {
      final reading = result.japaneseReading;
      await _voiceEngine.speakJapanese(
        ttsKanaText: reading?.hiraganaText ?? result.outputText,
        displayText: result.outputText,
        speed: speed,
        onProgress: handleProgress,
        onComplete: handleComplete,
      );
    } else {
      await _voiceEngine.speakEnglish(
        text: result.outputText,
        speed: speed,
        onProgress: handleProgress,
        onComplete: handleComplete,
      );
    }
  }

  void _scheduleContinuousHandoff() {
    _continuousNextTimer?.cancel();
    _continuousNextTimer = Timer(const Duration(milliseconds: 500), () {
      if (!_continuousMode || _textMode) return;
      if (_status is! InterpreterIdle) return;
      _direction = _direction.swapped;
      notifyListeners();
      toggleListening();
    });
  }

  Future<void> stopSpeaking() async {
    _continuousNextTimer?.cancel();
    await _voiceEngine.stop();
    if (_status is InterpreterSpeaking) {
      _status = const InterpreterIdle();
      notifyListeners();
    }
  }

  Future<void> toggleSaveCurrent() async {
    final id = _currentHistoryId;
    if (id == null) return;
    _isCurrentSaved = !_isCurrentSaved;
    await _database.setSaved(id, _isCurrentSaved);
    await _refreshHistory();
    notifyListeners();
  }

  Future<void> toggleHistoryItemSaved(TranslationHistoryItem item) async {
    final id = item.id;
    if (id == null) return;
    final nextSaved = !item.isSaved;
    await _database.setSaved(id, nextSaved);
    if (_currentHistoryId == id) {
      _isCurrentSaved = nextSaved;
    }
    await _refreshHistory();
    notifyListeners();
  }

  Future<void> deleteHistoryItem(TranslationHistoryItem item) async {
    final id = item.id;
    if (id == null) return;
    await _database.deleteById(id);
    if (_currentHistoryId == id) {
      _currentHistoryId = null;
      _isCurrentSaved = false;
    }
    await _refreshHistory();
    notifyListeners();
  }

  void restoreHistoryItem(TranslationHistoryItem item) {
    _stopActiveOperations();
    _direction = item.direction;
    _politenessLevel = item.politenessLevel;
    _currentHistoryId = item.id;
    _isCurrentSaved = item.isSaved;

    final hasReading = item.hiraganaText != null && item.romajiText != null;
    _currentResult = TranslationResult(
      direction: item.direction,
      politenessLevel: item.politenessLevel,
      sourceText: item.sourceText,
      outputText: item.outputText,
      sourceEngine: TranslationSourceEngine.bundledLexicon,
      politenessEnforced: item.direction == TranslationDirection.enToJa,
      japaneseReading: hasReading
          ? JapaneseReading(
              kanjiText: item.kanjiText ?? item.outputText,
              hiraganaText: item.hiraganaText!,
              romajiText: item.romajiText!,
              ttsKanaText: item.hiraganaText!.replaceAll(' ', ''),
            )
          : null,
    );
    notifyListeners();
  }

  Future<void> searchHistory(String query) async {
    _recentHistory = await _database.fetchRecent(query: query);
    _savedPhrases = await _database.fetchSaved(query: query);
    notifyListeners();
  }

  Future<bool> syncMlKitPackLocally() async {
    if (_syncingMlKit) return false;
    _syncingMlKit = true;
    notifyListeners();
    final ok = await _translator.syncMlKitOfflineModels();
    _syncingMlKit = false;
    notifyListeners();
    return ok;
  }

  Future<bool> downloadLocalLlmPack() async {
    if (_translator.localLlmDownloading || _translator.localLlmReady) {
      return _translator.localLlmReady;
    }
    notifyListeners();
    final ok = await _translator.downloadLocalLlmPack(
      onProgress: (_) => notifyListeners(),
    );
    notifyListeners();
    return ok;
  }

  void setFastVoiceMode(bool enabled) {
    _voiceEngine.setFastVoiceMode(enabled);
    notifyListeners();
  }

  void dismissError() {
    if (_status is InterpreterError) {
      _status = const InterpreterIdle();
      notifyListeners();
    }
  }

  void clearCanvas() {
    _stopActiveOperations();
    _currentResult = null;
    _currentHistoryId = null;
    _isCurrentSaved = false;
    notifyListeners();
  }

  Future<void> _persistHistoryInBackground(TranslationResult result) async {
    try {
      final saved = await _database.insert(result);
      if (_currentResult == result) {
        _currentHistoryId = saved.id;
        _isCurrentSaved = false;
      }
      await _refreshHistory();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _refreshHistory() async {
    _recentHistory = await _database.fetchRecent();
    _savedPhrases = await _database.fetchSaved();
  }

  void _stopActiveOperations() {
    _continuousNextTimer?.cancel();
    _speechEngine.stop();
    _voiceEngine.stop();
    _status = const InterpreterIdle();
  }

  @override
  void dispose() {
    _continuousNextTimer?.cancel();
    _speechEngine.stop();
    _voiceEngine.dispose();
    _translator.dispose();
    _database.close();
    super.dispose();
  }
}
