import 'package:flutter_test/flutter_test.dart';
import 'package:kotto/data/storage/translation_database.dart';
import 'package:kotto/domain/models/translation_models.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('persists, searches, bookmarks, and deletes local translations in SQLite', () async {
    final db = TranslationDatabase(databasePathOverride: inMemoryDatabasePath);
    addTearDown(db.close);

    final inserted = await db.insert(
      const TranslationResult(
        direction: TranslationDirection.enToJa,
        politenessLevel: PolitenessLevel.polite,
        sourceText: 'Where is the station?',
        outputText: 'すみません、駅はどこですか？',
        sourceEngine: TranslationSourceEngine.bundledLexicon,
        politenessEnforced: true,
        japaneseReading: JapaneseReading(
          kanjiText: 'すみません、駅はどこですか？',
          hiraganaText: 'すみません、 えき は どこ です か？',
          romajiText: 'Sumimasen, eki wa doko desu ka?',
          ttsKanaText: 'すみません、えきはどこですか？',
        ),
      ),
    );

    expect(inserted.id, isNotNull);
    final recent = await db.fetchRecent();
    expect(recent, hasLength(1));
    expect(recent.first.romajiText, 'Sumimasen, eki wa doko desu ka?');

    await db.setSaved(inserted.id!, true);
    final saved = await db.fetchSaved();
    expect(saved, hasLength(1));
    expect(saved.first.isSaved, isTrue);

    final searchHit = await db.fetchSaved(query: 'eki wa');
    expect(searchHit, hasLength(1));

    await db.deleteById(inserted.id!);
    expect(await db.fetchRecent(), isEmpty);
  });
}
