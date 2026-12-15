import 'package:speech_to_text/speech_to_text.dart';

import '../../domain/models/translation_models.dart';

abstract class KottoSpeechEngine {
  bool get isAvailable;
  Future<bool> initialize();
  Future<void> startListening({
    required TranslationDirection direction,
    required void Function(String words, bool isFinal) onResult,
    required void Function(double normalizedLevel) onSoundLevel,
    required void Function(String message) onError,
  });
  Future<void> stop();
}

/// On-device speech recognizer (never streams audio to external cloud servers).
class OnDeviceSpeechService implements KottoSpeechEngine {
  final SpeechToText _speech = SpeechToText();
  bool _available = false;

  @override
  bool get isAvailable => _available;

  @override
  Future<bool> initialize() async {
    if (_available) return true;
    try {
      _available = await _speech.initialize(
        debugLogging: false,
      );
      return _available;
    } catch (_) {
      _available = false;
      return false;
    }
  }

  @override
  Future<void> startListening({
    required TranslationDirection direction,
    required void Function(String words, bool isFinal) onResult,
    required void Function(double normalizedLevel) onSoundLevel,
    required void Function(String message) onError,
  }) async {
    final ready = await initialize();
    if (!ready) {
      onError(
        'On-device voice recognition is unavailable on this device. You can type directly below.',
      );
      return;
    }

    try {
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: direction.sourceLocaleId,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 3),
          onDevice: true,
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
        onSoundLevelChange: (level) {
          // SpeechToText reports dB roughly in [-2, 10] -> normalize into [0.0, 1.0].
          final normalized = ((level + 2.0) / 12.0).clamp(0.0, 1.0);
          onSoundLevel(normalized);
        },
        onResult: (result) {
          onResult(result.recognizedWords, result.finalResult);
        },
      );
    } catch (e) {
      onError(
        'Offline speech pack for ${direction.sourceLabel} is not installed on this device. Enable offline dictation in OS Settings or use text mode.',
      );
    }
  }

  @override
  Future<void> stop() async {
    if (_speech.isListening) {
      await _speech.stop();
    }
  }
}
