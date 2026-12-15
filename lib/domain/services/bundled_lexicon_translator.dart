import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/translation_models.dart';
import 'kana_romaji_converter.dart';

class _LexiconEntry {
  const _LexiconEntry({
    required this.enPhrases,
    required this.polite,
    required this.keigo,
  });

  final List<String> enPhrases;
  final String polite;
  final String keigo;
}

/// Zero-network bundled polite lexicon and slot-based compositional translator.
/// Guarantees immediate Airplane-Mode translation on first launch.
class BundledLexiconTranslator {
  final List<_LexiconEntry> _entries = [];
  final Map<String, String> _enToJaNouns = {};
  final Map<String, String> _jaToEnNouns = {};
  final Map<String, String> _hiraToEnPhrases = {};

  bool get isLoaded => _entries.isNotEmpty;
  int get phraseCount => _entries.length;

  Future<void> loadFromAsset([
    String assetPath = 'assets/data/polite_lexicon.json',
  ]) async {
    if (_entries.isNotEmpty) return;
    final raw = await rootBundle.loadString(assetPath);
    loadFromJsonString(raw);
  }

  void loadFromJsonString(String rawJson) {
    _entries.clear();
    _enToJaNouns.clear();
    _jaToEnNouns.clear();

    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final rawEntries = decoded['entries'] as List<dynamic>? ?? const [];
    for (final item in rawEntries) {
      final map = item as Map<String, dynamic>;
      final enList = (map['en'] as List<dynamic>)
          .map((e) => _normalizeEn(e.toString()))
          .toList();
      _entries.add(
        _LexiconEntry(
          enPhrases: enList,
          polite: map['polite'] as String,
          keigo: map['keigo'] as String,
        ),
      );
    }

    final nouns = decoded['nouns'] as Map<String, dynamic>? ?? const {};
    nouns.forEach((key, value) {
      final enKey = _normalizeEn(key);
      final jaVal = value.toString();
      _enToJaNouns[enKey] = jaVal;
      _jaToEnNouns.putIfAbsent(jaVal, () => key);
    });
  }

  /// Builds a pure-Hiragana lookup index so Romaji JP->EN queries match
  /// Kanji lexicon entries instantaneously even in Airplane Mode.
  void indexHiraganaReadings(String Function(String jaText) toHiragana) {
    _hiraToEnPhrases.clear();
    for (final entry in _entries) {
      final en = _capitalize(entry.enPhrases.first);
      final pHira = _normalizeJa(toHiragana(entry.polite));
      final kHira = _normalizeJa(toHiragana(entry.keigo));
      if (pHira.isNotEmpty) _hiraToEnPhrases.putIfAbsent(pHira, () => en);
      if (kHira.isNotEmpty) _hiraToEnPhrases.putIfAbsent(kHira, () => en);
    }
    _jaToEnNouns.forEach((kanji, en) {
      final hira = _normalizeJa(toHiragana(kanji));
      if (hira.isNotEmpty) {
        _hiraToEnPhrases.putIfAbsent(hira, () => _capitalize(en));
      }
    });
  }

  /// Attempts zero-network translation. Returns null if open-vocabulary ML Kit is needed.
  String? translate({
    required String input,
    required TranslationDirection direction,
    required PolitenessLevel politenessLevel,
  }) {
    final trimmed = input.trim();
    if (trimmed.isEmpty) return null;

    return direction == TranslationDirection.enToJa
        ? _translateEnToJa(trimmed, politenessLevel)
        : _translateJaToEn(trimmed);
  }

  String? _translateEnToJa(String input, PolitenessLevel level) {
    final normalized = _normalizeEn(input);

    for (final entry in _entries) {
      if (entry.enPhrases.contains(normalized)) {
        return level == PolitenessLevel.formalKeigo
            ? entry.keigo
            : entry.polite;
      }
    }

    final compositional = _tryCompositionalEnToJa(normalized, level);
    if (compositional != null) return compositional;

    final singleNoun = _enToJaNouns[normalized];
    if (singleNoun != null) {
      return level == PolitenessLevel.formalKeigo
          ? '$singleNounでございます。'
          : '$singleNounです。';
    }

    return null;
  }

  String? _tryCompositionalEnToJa(String normalized, PolitenessLevel level) {
    final whereMatch = RegExp(
      r'^(?:excuse me )?where is (?:the |a |an )?(.+)$',
    ).firstMatch(normalized);
    if (whereMatch != null) {
      final noun = _enToJaNouns[whereMatch.group(1)!.trim()];
      if (noun != null) {
        return level == PolitenessLevel.formalKeigo
            ? '恐れ入りますが、$nounはどちらでしょうか？'
            : 'すみません、$nounはどこですか？';
      }
    }

    final howMuchMatch = RegExp(
      r'^how much is (?:the |a |an |this )?(.+)$',
    ).firstMatch(normalized);
    if (howMuchMatch != null) {
      final noun = _enToJaNouns[howMuchMatch.group(1)!.trim()];
      if (noun != null) {
        return level == PolitenessLevel.formalKeigo
            ? '$nounはおいくらでしょうか？'
            : '$nounはいくらですか？';
      }
    }

    final wantMatch = RegExp(
      r'^(?:i would like |i want |can i have |give me )(?:the |a |an |some )?(.+?)(?: please)?$',
    ).firstMatch(normalized);
    if (wantMatch != null) {
      final noun = _enToJaNouns[wantMatch.group(1)!.trim()];
      if (noun != null) {
        return level == PolitenessLevel.formalKeigo
            ? '$nounをいただけますでしょうか？'
            : '$nounをお願いします。';
      }
    }

    final nameMatch = RegExp(
      r'^my name is ([a-z]+(?:\s+[a-z]+){0,3})$',
    ).firstMatch(normalized);
    if (nameMatch != null) {
      final rawName = nameMatch.group(1)!.trim();
      if (!_enToJaNouns.containsKey(rawName)) {
        final formattedName = rawName
            .split(' ')
            .where((w) => w.isNotEmpty)
            .map((w) => w[0].toUpperCase() + w.substring(1))
            .join(' ');
        return '$formattedNameと申します。';
      }
    }

    final goToMatch = RegExp(
      r'^(?:i want to go to|please take me to|take me to) (?:the )?(.+)$',
    ).firstMatch(normalized);
    if (goToMatch != null) {
      final noun = _enToJaNouns[goToMatch.group(1)!.trim()];
      if (noun != null) {
        return level == PolitenessLevel.formalKeigo
            ? '$nounまでお願いできますでしょうか？'
            : '$nounまでお願いします。';
      }
    }

    final haveMatch = RegExp(
      r'^(?:do you have|is there) (?:a |an |any )?(.+)$',
    ).firstMatch(normalized);
    if (haveMatch != null) {
      final noun = _enToJaNouns[haveMatch.group(1)!.trim()];
      if (noun != null) {
        return level == PolitenessLevel.formalKeigo
            ? '$nounはございますでしょうか？'
            : '$nounはありますか？';
      }
    }

    final likeMatch = RegExp(
      r'^(?:i like|i love) (?:the )?(.+)$',
    ).firstMatch(normalized);
    if (likeMatch != null) {
      final noun = _enToJaNouns[likeMatch.group(1)!.trim()];
      if (noun != null) {
        return level == PolitenessLevel.formalKeigo
            ? '$nounが大変好きでございます。'
            : '$nounが好きです。';
      }
    }

    return null;
  }

  String? _translateJaToEn(String input) {
    final cleanJa = _normalizeJa(input);
    final asHira = _normalizeJa(KanaRomajiConverter.katakanaToHiragana(input));
    final romajiConverted = RegExp(r"^[a-zA-Z0-9\s,.?!'’\-āīūēō]+$").hasMatch(input.trim())
        ? _normalizeJa(KanaRomajiConverter.romajiToHiragana(input))
        : null;

    for (final entry in _entries) {
      final pNorm = _normalizeJa(entry.polite);
      final kNorm = _normalizeJa(entry.keigo);
      if (pNorm == cleanJa ||
          kNorm == cleanJa ||
          pNorm == asHira ||
          kNorm == asHira ||
          (romajiConverted != null &&
              (pNorm == romajiConverted || kNorm == romajiConverted))) {
        return _capitalize(entry.enPhrases.first);
      }
    }

    final hiraHit = _hiraToEnPhrases[asHira] ??
        (romajiConverted != null ? _hiraToEnPhrases[romajiConverted] : null);
    if (hiraHit != null) return hiraHit;

    final nounHit = _jaToEnNouns[cleanJa] ??
        (romajiConverted != null ? _jaToEnNouns[romajiConverted] : null);
    if (nounHit != null) {
      return _capitalize(nounHit);
    }

    return null;
  }

  String _normalizeEn(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r"['’]"), ' ')
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String _normalizeJa(String text) {
    return text
        .replaceAll(RegExp(r'[。？！?!、\s]'), '')
        .trim();
  }

  String _capitalize(String s) {
    if (s.isEmpty) return s;
    return s[0].toUpperCase() + s.substring(1);
  }
}
