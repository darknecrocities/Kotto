# Kotto

Minimalist offline English-Japanese live voice and text interpreter built with Flutter for iOS and Android.

## Key Capabilities

- **Mandatory Polite Japanese Output**: Every English to Japanese translation enforces polite Teineigo (`丁寧 · です/ます`) by default with an instant step-up toggle to Formal Keigo (`敬語`). Casual or rude Japanese output is unrepresentable in the domain model.
- **Read-Aloud First Display**: Japanese output leads with word-spaced Hepburn **Romaji** and **Hiragana (`ひらがな`)** so you can read aloud immediately, with standard Kanji/Kana softly underneath (plus copy and fullscreen show-to-local card).
- **Natural Local Japanese Male Voice**: Uses bundled **Sherpa-ONNX Kokoro INT8** (`jm_kumo`, speaker ID `41`) running in a background Isolate with `1.0x` normal and `0.75x` slow-speak replay, with automatic fallback to native OS enhanced Japanese male voices (`Otoya`/`Hattori` on iOS, `ja-jp-x-jad-local` on Android).
- **100% Local Operation**: Zero cloud translation or cloud TTS APIs. Ships with a bundled zero-network polite lexicon + compositional engine, pure-Dart Kuromoji IPADIC morphological reader, local SQLite phrasebook (`sqflite`), on-device speech recognition (`speech_to_text`), and optional local ML Kit on-device pack caching.
- **Two-Tone Craftsmanship**: Cool Alabaster White (`#F7F9FC`) and Deep Aizome Cobalt (`#1E4FD6`) with custom geometric vector brand assets and adaptive layouts across Compact, Medium, and Expanded screens.

## Local Setup

1. Provision the local Kokoro INT8 male voice model and Whisper-tiny INT8 offline EN+JP ASR model (kept out of git history):

```bash
./scripts/fetch_kokoro_model.sh
./scripts/fetch_whisper_model.sh
```

2. Install Flutter packages:

```bash
flutter pub get
```

3. Run static analysis and all unit, SQLite, and responsive widget tests:

```bash
flutter analyze
flutter test
```

4. Run on an iOS or Android device/emulator:

```bash
flutter run
```

## Architecture

- `lib/domain/` — Pure-Dart models, idempotent `JapanesePolitenessEngine`, `JapaneseMorphTokenizer` (Kuromoji IPADIC), `JapaneseReadingEngine` (Kanji -> Hiragana & particle-aware Romaji), and `BundledLexiconTranslator`.
- `lib/data/` — Local adapters: `KokoroVoiceService` (`sherpa_onnx` Isolate + native male fallback), `LocalTranslationService` (bundled lexicon + on-device ML Kit), `OnDeviceSpeechService`, and `TranslationDatabase` (`sqflite`).
- `lib/presentation/` — Two-tone design tokens (`KottoTheme`), declarative `InterpreterController`, adaptive `InterpreterScreen`, read-aloud display, live acoustic waveform dock, local SQLite phrasebook sheet, and local engine inspector.
- `assets/brand/` — Two-tone vector SVG master marks and rendered iOS/Android launcher icons and splash assets.
