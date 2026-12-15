import 'package:kuromoji/kuromoji.dart';

/// Immutable typed morphological token parsed once at the Kuromoji boundary.
class JapaneseToken {
  const JapaneseToken({
    required this.surfaceForm,
    required this.pos,
    required this.posDetail1,
    required this.conjugatedType,
    required this.conjugatedForm,
    required this.reading,
    required this.pronunciation,
  });

  final String surfaceForm;
  final String pos;
  final String posDetail1;
  final String conjugatedType;
  final String conjugatedForm;
  final String? reading;
  final String? pronunciation;
}

/// Typed boundary wrapper over pure-Dart Kuromoji that preserves punctuation
/// (Kuromoji's internal split strips `、` and `。`).
class JapaneseMorphTokenizer {
  JapaneseMorphTokenizer._(this._rawTokenizer);

  final dynamic _rawTokenizer;

  static Future<JapaneseMorphTokenizer> build() async {
    final raw = await TokenizerBuilder().build();
    return JapaneseMorphTokenizer._(raw);
  }

  List<JapaneseToken> tokenize(String text) {
    final out = <JapaneseToken>[];
    final pattern = RegExp(r'([、。？！?!]+)');
    var cursor = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > cursor) {
        _appendSegment(text.substring(cursor, match.start), out);
      }
      final punct = match.group(0)!;
      out.add(
        JapaneseToken(
          surfaceForm: punct,
          pos: '記号',
          posDetail1: '句点',
          conjugatedType: '*',
          conjugatedForm: '*',
          reading: punct,
          pronunciation: punct,
        ),
      );
      cursor = match.end;
    }

    if (cursor < text.length) {
      _appendSegment(text.substring(cursor), out);
    }

    return out;
  }

  void _appendSegment(String segment, List<JapaneseToken> out) {
    final trimmed = segment.trim();
    if (trimmed.isEmpty) return;

    final rawList = _rawTokenizer.tokenize(trimmed) as List<Map<String, dynamic>>;
    for (final map in rawList) {
      final surface = (map['surface_form'] ?? '').toString();
      if (surface.isEmpty) continue;
      out.add(
        JapaneseToken(
          surfaceForm: surface,
          pos: (map['pos'] ?? '').toString(),
          posDetail1: (map['pos_detail_1'] ?? '').toString(),
          conjugatedType: (map['conjugated_type'] ?? '').toString(),
          conjugatedForm: (map['conjugated_form'] ?? '').toString(),
          reading: map['reading']?.toString(),
          pronunciation: map['pronunciation']?.toString(),
        ),
      );
    }
  }
}
