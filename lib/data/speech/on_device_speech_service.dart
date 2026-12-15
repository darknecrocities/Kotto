import 'package:flutter/foundation.dart';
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
    required VoidCallback onDone,
  });
  Future<void> stop();
}

/// Resilient speech recognizer: prefers on-device offline recognition,
/// resolves exact platform locale IDs, surfaces all native status/error callbacks,
/// and falls back cleanly if a device lacks an offline speech pack for a locale.
class OnDeviceSpeechService implements KottoSpeechEngine {
  final SpeechToText _speech = SpeechToText();
  bool _available = false;
  List<LocaleName> _locales = const [];

  void Function(String message)? _activeOnError;
  VoidCallback? _activeOnDone;
  TranslationDirection? _activeDirection;
  void Function(String words, bool isFinal)? _activeOnResult;
  void Function(double normalizedLevel)? _activeOnSoundLevel;
  bool _retriedWithoutOnDevice = false;
  bool _retriedDefaultLocale = false;

  @override
  bool get isAvailable => _available;

  @override
  Future<bool> initialize() async {
    if (_available) return true;
    try {
      _available = await _speech.initialize(
        debugLogging: false,
        onError: (error) {
          debugPrint('Kotto Speech error: ${error.errorMsg} (permanent=${error.permanent})');
          _handleNativeError(error.errorMsg);
        },
        onStatus: (status) {
          debugPrint('Kotto Speech status: $status');
          if (status == 'done' || status == 'notListening') {
            _activeOnDone?.call();
          }
        },
      );
      if (_available) {
        _locales = await _speech.locales();
      }
      return _available;
    } catch (e) {
      debugPrint('Kotto Speech init exception: $e');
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
    required VoidCallback onDone,
  }) async {
    final ready = await initialize();
    if (!ready) {
      onError(
        'Voice recognition is unavailable on this device. Check microphone permission or type below.',
      );
      return;
    }

    _activeDirection = direction;
    _activeOnResult = onResult;
    _activeOnSoundLevel = onSoundLevel;
    _activeOnError = onError;
    _activeOnDone = onDone;
    _retriedWithoutOnDevice = false;
    _retriedDefaultLocale = false;

    await _beginListen(
      direction: direction,
      preferOnDevice: true,
      useDefaultLocale: false,
    );
  }

  Future<void> _beginListen({
    required TranslationDirection direction,
    required bool preferOnDevice,
    required bool useDefaultLocale,
  }) async {
    final localeId = useDefaultLocale ? null : _resolveLocaleId(direction);
    debugPrint(
      'Kotto Speech startListening: locale=$localeId preferOnDevice=$preferOnDevice',
    );
    try {
      await _speech.listen(
        listenOptions: SpeechListenOptions(
          localeId: localeId,
          listenFor: const Duration(seconds: 30),
          pauseFor: const Duration(seconds: 3),
          onDevice: preferOnDevice,
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
        onSoundLevelChange: (level) {
          final normalized = ((level + 2.0) / 12.0).clamp(0.0, 1.0);
          _activeOnSoundLevel?.call(normalized);
        },
        onResult: (result) {
          _activeOnResult?.call(result.recognizedWords, result.finalResult);
        },
      );
    } catch (e) {
      debugPrint('Kotto Speech listen exception (onDevice=$preferOnDevice): $e');
      if (preferOnDevice && !_retriedWithoutOnDevice) {
        _retriedWithoutOnDevice = true;
        await _beginListen(
          direction: direction,
          preferOnDevice: false,
          useDefaultLocale: useDefaultLocale,
        );
        return;
      }
      _activeOnError?.call(
        'Could not start voice recognition for ${direction.sourceLabel}. You can type directly below.',
      );
    }
  }

  void _handleNativeError(String errorMsg) {
    final lower = errorMsg.toLowerCase();
    final isOfflinePackMissing = lower.contains('language') ||
        lower.contains('network') ||
        lower.contains('client') ||
        lower.contains('server') ||
        lower.contains('unavailable');

    if (isOfflinePackMissing &&
        !_retriedWithoutOnDevice &&
        _activeDirection != null) {
      _retriedWithoutOnDevice = true;
      debugPrint('Kotto Speech retrying with system default recognizer (onDevice=false)...');
      _beginListen(
        direction: _activeDirection!,
        preferOnDevice: false,
        useDefaultLocale: false,
      );
      return;
    }

    if (lower.contains('language') &&
        !_retriedDefaultLocale &&
        _activeDirection != null) {
      _retriedDefaultLocale = true;
      debugPrint('Kotto Speech retrying with device default locale...');
      _beginListen(
        direction: _activeDirection!,
        preferOnDevice: false,
        useDefaultLocale: true,
      );
      return;
    }

    if (lower.contains('no_match') || lower.contains('speech_timeout')) {
      _activeOnError?.call('No speech detected. Tap the mic and speak clearly.');
      return;
    }

    if (lower.contains('permission')) {
      _activeOnError?.call('Microphone permission is required for voice input.');
      return;
    }

    _activeOnError?.call('Voice input interrupted ($errorMsg). Tap the mic to try again.');
  }

  String _resolveLocaleId(TranslationDirection direction) {
    final wantedPrefix = direction == TranslationDirection.enToJa ? 'en' : 'ja';
    final wantedExact = direction == TranslationDirection.enToJa ? 'en-us' : 'ja-jp';

    for (final loc in _locales) {
      final bcp = loc.localeId.replaceAll('_', '-');
      if (bcp.toLowerCase() == wantedExact) return bcp;
    }
    for (final loc in _locales) {
      final bcp = loc.localeId.replaceAll('_', '-');
      if (bcp.toLowerCase().startsWith(wantedPrefix)) return bcp;
    }
    return direction.sourceLocaleId;
  }

  @override
  Future<void> stop() async {
    _activeOnDone = null;
    _activeOnError = null;
    if (_speech.isListening) {
      await _speech.stop();
    }
  }
}
