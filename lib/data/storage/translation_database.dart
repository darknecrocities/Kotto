import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../domain/models/translation_models.dart';

abstract class TranslationStore {
  Future<TranslationHistoryItem> insert(TranslationResult result);
  Future<List<TranslationHistoryItem>> fetchRecent({
    String? query,
    int limit = 60,
  });
  Future<List<TranslationHistoryItem>> fetchSaved({
    String? query,
    int limit = 100,
  });
  Future<void> setSaved(int id, bool isSaved);
  Future<void> deleteById(int id);
  Future<void> clearUnsaved();
  Future<void> close();
}

/// Real local SQLite persistence for Kotto translation history and saved phrases.
class TranslationDatabase implements TranslationStore {
  TranslationDatabase({this.databasePathOverride});

  final String? databasePathOverride;
  Database? _db;

  Future<Database> _open() async {
    if (_db != null && _db!.isOpen) return _db!;
    final dbPath = databasePathOverride ??
        p.join(await getDatabasesPath(), 'kotto_translations.db');
    _db = await openDatabase(
      dbPath,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE translations (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            direction TEXT NOT NULL,
            politeness_level TEXT NOT NULL,
            source_text TEXT NOT NULL,
            output_text TEXT NOT NULL,
            kanji_text TEXT,
            hiragana_text TEXT,
            romaji_text TEXT,
            is_saved INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_translations_created ON translations(created_at DESC)',
        );
        await db.execute(
          'CREATE INDEX idx_translations_saved ON translations(is_saved, created_at DESC)',
        );
      },
    );
    return _db!;
  }

  @override
  Future<TranslationHistoryItem> insert(TranslationResult result) async {
    final db = await _open();
    final now = DateTime.now();
    final reading = result.japaneseReading;
    final id = await db.insert('translations', {
      'direction': result.direction.name,
      'politeness_level': result.politenessLevel.name,
      'source_text': result.sourceText,
      'output_text': result.outputText,
      'kanji_text': reading?.kanjiText,
      'hiragana_text': reading?.hiraganaText,
      'romaji_text': reading?.romajiText,
      'is_saved': 0,
      'created_at': now.millisecondsSinceEpoch,
    });
    return TranslationHistoryItem(
      id: id,
      direction: result.direction,
      politenessLevel: result.politenessLevel,
      sourceText: result.sourceText,
      outputText: result.outputText,
      kanjiText: reading?.kanjiText,
      hiraganaText: reading?.hiraganaText,
      romajiText: reading?.romajiText,
      isSaved: false,
      createdAt: now,
    );
  }

  @override
  Future<List<TranslationHistoryItem>> fetchRecent({
    String? query,
    int limit = 60,
  }) async {
    final db = await _open();
    final trimmed = query?.trim() ?? '';
    final List<Map<String, Object?>> rows;
    if (trimmed.isEmpty) {
      rows = await db.query(
        'translations',
        orderBy: 'created_at DESC',
        limit: limit,
      );
    } else {
      final like = '%$trimmed%';
      rows = await db.query(
        'translations',
        where:
            'source_text LIKE ? OR output_text LIKE ? OR romaji_text LIKE ? OR hiragana_text LIKE ?',
        whereArgs: [like, like, like, like],
        orderBy: 'created_at DESC',
        limit: limit,
      );
    }
    return rows.map(_fromRow).toList();
  }

  @override
  Future<List<TranslationHistoryItem>> fetchSaved({
    String? query,
    int limit = 100,
  }) async {
    final db = await _open();
    final trimmed = query?.trim() ?? '';
    final List<Map<String, Object?>> rows;
    if (trimmed.isEmpty) {
      rows = await db.query(
        'translations',
        where: 'is_saved = 1',
        orderBy: 'created_at DESC',
        limit: limit,
      );
    } else {
      final like = '%$trimmed%';
      rows = await db.query(
        'translations',
        where:
            'is_saved = 1 AND (source_text LIKE ? OR output_text LIKE ? OR romaji_text LIKE ? OR hiragana_text LIKE ?)',
        whereArgs: [like, like, like, like],
        orderBy: 'created_at DESC',
        limit: limit,
      );
    }
    return rows.map(_fromRow).toList();
  }

  @override
  Future<void> setSaved(int id, bool isSaved) async {
    final db = await _open();
    await db.update(
      'translations',
      {'is_saved': isSaved ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  @override
  Future<void> deleteById(int id) async {
    final db = await _open();
    await db.delete('translations', where: 'id = ?', whereArgs: [id]);
  }

  @override
  Future<void> clearUnsaved() async {
    final db = await _open();
    await db.delete('translations', where: 'is_saved = 0');
  }

  @override
  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = null;
  }

  TranslationHistoryItem _fromRow(Map<String, Object?> row) {
    final directionName = row['direction'] as String? ?? 'enToJa';
    final politenessName = row['politeness_level'] as String? ?? 'polite';
    return TranslationHistoryItem(
      id: row['id'] as int?,
      direction: TranslationDirection.values.firstWhere(
        (d) => d.name == directionName,
        orElse: () => TranslationDirection.enToJa,
      ),
      politenessLevel: PolitenessLevel.values.firstWhere(
        (p) => p.name == politenessName,
        orElse: () => PolitenessLevel.polite,
      ),
      sourceText: row['source_text'] as String? ?? '',
      outputText: row['output_text'] as String? ?? '',
      kanjiText: row['kanji_text'] as String?,
      hiraganaText: row['hiragana_text'] as String?,
      romajiText: row['romaji_text'] as String?,
      isSaved: (row['is_saved'] as int? ?? 0) == 1,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        row['created_at'] as int? ?? 0,
      ),
    );
  }
}
