import 'package:flutter/material.dart';

import 'core/theme/kotto_theme.dart';
import 'data/speech/on_device_speech_service.dart';
import 'data/storage/translation_database.dart';
import 'data/translation/local_translation_service.dart';
import 'data/tts/kokoro_voice_service.dart';
import 'presentation/controllers/interpreter_controller.dart';
import 'presentation/screens/interpreter_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KottoApp());
}

class KottoApp extends StatefulWidget {
  const KottoApp({
    super.key,
    this.controllerOverride,
  });

  final InterpreterController? controllerOverride;

  @override
  State<KottoApp> createState() => _KottoAppState();
}

class _KottoAppState extends State<KottoApp> {
  late final InterpreterController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    if (widget.controllerOverride != null) {
      _controller = widget.controllerOverride!;
      _ownsController = false;
    } else {
      _ownsController = true;
      _controller = InterpreterController(
        translator: LocalTranslationService(),
        voiceEngine: KokoroVoiceService(),
        speechEngine: OnDeviceSpeechService(),
        database: TranslationDatabase(),
      );
      _controller.initialize();
    }
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Kotto',
      debugShowCheckedModeBanner: false,
      theme: KottoTheme.light(),
      home: InterpreterScreen(controller: _controller),
    );
  }
}
