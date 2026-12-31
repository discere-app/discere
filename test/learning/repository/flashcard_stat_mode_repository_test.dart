import 'package:discere/learning/model/flashcard_stat.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/subdeck_structure.dart';
import 'package:discere/learning/repository/flashcard_stat_mode_repository.dart';
import 'package:discere/learning/repository/flashcard_stat_repository.dart';
import 'package:discere/learning/repository/subdeck_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite/sqflite.dart';

import '../../support/in_memory_user_database.dart';

const _deckId = 'reef';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database db;
  late FlashcardStatModeRepository repository;
  late SubdeckRepository subdecks;

  FlashcardStat due(String speciesId, LearningMode mode, int day) =>
      FlashcardStat(
        speciesId: speciesId,
        deckId: _deckId,
        learningMode: mode,
        nextReviewDate: DateTime(2026, 9, day),
      );

  setUp(() async {
    db = await openInMemoryUserDatabase();
    repository = FlashcardStatModeRepository(database: db);
    subdecks = SubdeckRepository(database: db);
    await db.insert('decks', {'id': _deckId, 'name': 'Reef'});
    await db.insert('deck_config', {
      'deck_id': _deckId,
      'learning_mode': LearningMode.family.storageValue,
    });
    await FlashcardStatRepository(database: db).insertOrUpdateFlashcardStats({
      due('fish', LearningMode.family, 1),
      due('fish', LearningMode.genus, 2),
      due('coral', LearningMode.family, 3),
      due('coral', LearningMode.genus, 4),
    });
  });

  tearDown(() => db.close());

  Future<Set<(String, LearningMode, int)>> activeRows() async => {
    for (final row in await repository.getActiveModeReviewDates())
      (row.speciesId, row.learningMode, row.due.day),
  };

  group('getActiveModeReviewDates', () {
    Future<void> coralsByGenus({bool active = true}) async {
      await subdecks.writeStructure(
        _deckId,
        const SubdeckStructure(
          subdecks: [
            (id: 'corals', name: 'Corals', learningMode: LearningMode.genus),
          ],
          subdeckIdBySpeciesId: {'coral': 'corals'},
          subdeckIdByUnresolvedName: {},
        ),
      );
      if (!active) await subdecks.setActiveSubdecks(_deckId, {});
    }

    test('reads a species of a subdeck with its own mode in that mode, every '
        'other species in the deck\'s', () async {
      await coralsByGenus();

      expect(await activeRows(), {
        ('fish', LearningMode.family, 1),
        ('coral', LearningMode.genus, 4),
      });
    });

    test('a switched-off subdeck sets no mode', () async {
      await coralsByGenus(active: false);

      expect(await activeRows(), {
        ('fish', LearningMode.family, 1),
        ('coral', LearningMode.family, 3),
      });
    });
  });
}
