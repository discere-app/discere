import 'dart:io';

import 'package:discere/catalog/repository/taxon_assignment_repository.dart';
import 'package:discere/learning/flashcard/service/flashcard_review_service.dart';
import 'package:discere/learning/model/deck_config.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/flashcard_stat.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/name_type.dart';
import 'package:discere/learning/model/subdeck_structure.dart';
import 'package:discere/learning/repository/flashcard_stat_mode_repository.dart';
import 'package:discere/learning/repository/flashcard_stat_repository.dart';
import 'package:discere/learning/repository/subdeck_repository.dart';
import 'package:discere/learning/service/answerable_cards_service.dart';
import 'package:discere/shared/persistence/user_data_writes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../../mocks.mocks.dart';
import '../../support/in_memory_user_database.dart';

/// A species without an answer in a learning mode is no card there, against
/// real databases: a copy of the reference fixture and an in-memory user
/// database.
///
/// In family mode two species of the deck have no answer: Kynaria cynara
/// sits under the placeholder family "Not assigned", and Amphiprion
/// ocellaris loses its family, cut from its genus in the copy. Three sharks
/// have one. In species mode all five do.
const _deckId = 'deck-1';
const _placeholderFamily = 'discere:species:92182'; // Kynaria cynara
const _noFamily = 'discere:species:6002'; // Amphiprion ocellaris
const _sharks = {
  'discere:species:694', // Carcharodon carcharias
  'discere:species:834', // Prionace glauca
  'discere:species:847', // Sphyrna lewini
};
const _withoutAnswer = {_placeholderFamily, _noFamily};

const _family = DeckConfig(deckId: _deckId, learningMode: LearningMode.family);
const _species = DeckConfig(deckId: _deckId);
const _familyModes = DeckLearningModes.uniform(LearningMode.family);
const _speciesModes = DeckLearningModes.uniform(LearningMode.species);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Directory tempDir;
  late Database referenceDb;
  late Database userDb;
  late FlashcardStatRepository stats;
  late FlashcardStatModeRepository modeStats;
  late SubdeckRepository subdecks;
  late AnswerableCardsService answerableCards;
  late MockSpeciesMediaService media;
  late FlashcardReviewService review;
  late String amphiprionFamily;

  Future<void> addRows(Set<String> speciesIds, LearningMode mode) =>
      stats.insertOrUpdateFlashcardStats({
        for (final id in speciesIds)
          FlashcardStat(speciesId: id, deckId: _deckId, learningMode: mode),
      });

  Future<FlashcardStat?> rowOf(String speciesId, LearningMode mode) =>
      stats.getFlashcardStat(speciesId, _deckId, mode);

  Future<Set<String>> initializedIn(LearningMode mode) async => {
    for (final MapEntry(key: id, value: date)
        in (await modeStats.getNextReviewDates(
          _deckId,
          mode,
          NameType.commonName,
        )).entries)
      if (date != null) id,
  };

  /// A row as a past review left it: due, with FSRS state.
  FlashcardStat reviewed(String speciesId, LearningMode mode) => FlashcardStat(
    speciesId: speciesId,
    deckId: _deckId,
    learningMode: mode,
    stability: 4.2,
    difficulty: 5.1,
    lastReviewDate: DateTime(2026, 9, 1),
    nextReviewDate: DateTime(2026, 9, 3),
    cardState: CardState.review,
  );

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('answerable_cards');
    final path = p.join(tempDir.path, 'reference.db');
    await File('test/fixtures/discere_reference_test.db').copy(path);
    referenceDb = await databaseFactoryFfi.openDatabase(path);
    amphiprionFamily =
        (await referenceDb.query(
              'genera',
              columns: ['family'],
              where: 'id = ?',
              whereArgs: ['discere:genus:5106'],
            )).single['family']
            as String;
    await referenceDb.update(
      'genera',
      {'family': null},
      where: 'id = ?',
      whereArgs: ['discere:genus:5106'], // Amphiprion
    );

    userDb = await openInMemoryUserDatabase();
    await userDb.insert('decks', {
      'id': _deckId,
      'name': 'Reef',
      'description': '',
    });
    stats = FlashcardStatRepository(database: userDb);
    modeStats = FlashcardStatModeRepository(database: userDb);
    subdecks = SubdeckRepository(database: userDb);
    answerableCards = AnswerableCardsService(
      stats,
      modeStats,
      TaxonAssignmentRepository(database: referenceDb),
      subdecks,
    );
    media = MockSpeciesMediaService();
    // The tests look at which species a session asks for, not at the cards.
    when(media.resolveAllFromCache(any)).thenAnswer((_) async => []);
    review = FlashcardReviewService(
      stats,
      media,
      MockSpeciesPhotoGapAckRepository(),
      modeStats: modeStats,
      answerableCards: answerableCards,
      userDataWrites: UserDataWrites(),
    );
    await addRows({..._withoutAnswer, ..._sharks}, LearningMode.species);
  });

  tearDown(() async {
    await userDb.close();
    await referenceDb.close();
    await tempDir.delete(recursive: true);
  });

  test('finds the species without an answer in family mode, and none in '
      'species mode', () async {
    expect(
      await answerableCards.speciesWithoutCard(_deckId, _familyModes),
      _withoutAnswer,
    );
    expect(
      await answerableCards.speciesWithoutCard(_deckId, _speciesModes),
      isEmpty,
    );
  });

  test('in family mode a species without an answer is neither initialized, '
      'counted nor due', () async {
    await review.initializeNextBatch(_deckId, _family, _familyModes);

    expect(await initializedIn(LearningMode.family), _sharks);
    final stat = await answerableCards.deckStat(_family);
    expect(
      (stat.totalCount, stat.uninitializedCount, stat.dueCount),
      (3, 0, 3),
    );
    await review.getFlashCardsForReview(_deckId, _family, _familyModes);
    verify(media.resolveAllFromCache(_sharks)).called(1);
  });

  test(
    'in species mode both count and are initialized like any other',
    () async {
      await review.initializeNextBatch(_deckId, _species, _speciesModes);

      expect(await initializedIn(LearningMode.species), {
        ..._withoutAnswer,
        ..._sharks,
      });
      final stat = await answerableCards.deckStat(_species);
      expect(
        (stat.totalCount, stat.uninitializedCount, stat.dueCount),
        (5, 0, 5),
      );
    },
  );

  test('a species with rows only in the mode it has no answer in stays in '
      'the deck', () async {
    await userDb.delete(
      'flashcard_stats',
      where: 'species_id = ?',
      whereArgs: [_placeholderFamily],
    );
    await stats.insertOrUpdateFlashcardStats({
      reviewed(_placeholderFamily, LearningMode.family),
    });

    await review.getFlashCardsForReview(_deckId, _family, _familyModes);
    await review.initializeNextBatch(_deckId, _family, _familyModes);

    expect(
      await stats.getSpeciesIdsByDeckId(_deckId),
      contains(_placeholderFamily),
    );
    final row = await rowOf(_placeholderFamily, LearningMode.family);
    expect(row!.nextReviewDate, DateTime(2026, 9, 3));
    expect(row.stability, 4.2);
  });

  test('a scheduled row without an answer is neither counted nor handed out, '
      'and keeps its learning state', () async {
    await stats.insertOrUpdateFlashcardStats({
      reviewed(_noFamily, LearningMode.family),
      reviewed('discere:species:694', LearningMode.family),
    });

    final stat = await answerableCards.deckStat(_family);
    await review.getFlashCardsForReview(_deckId, _family, _familyModes);

    expect(
      (stat.totalCount, stat.uninitializedCount, stat.dueCount),
      (3, 2, 1),
    );
    verify(media.resolveAllFromCache({'discere:species:694'})).called(1);
    final kept = await rowOf(_noFamily, LearningMode.family);
    expect(kept!.nextReviewDate, DateTime(2026, 9, 3));
    expect(kept.lastReviewDate, DateTime(2026, 9, 1));
    expect((kept.stability, kept.difficulty), (4.2, 5.1));
    expect(kept.cardState, CardState.review);
  });

  test('a species that gains its answer again carries on from its stored '
      'learning state', () async {
    await stats.insertOrUpdateFlashcardStats({
      reviewed(_noFamily, LearningMode.family),
    });
    await referenceDb.update(
      'genera',
      {'family': amphiprionFamily},
      where: 'id = ?',
      whereArgs: ['discere:genus:5106'],
    );

    final stat = await answerableCards.deckStat(_family);
    await review.getFlashCardsForReview(_deckId, _family, _familyModes);

    expect(
      (stat.totalCount, stat.uninitializedCount, stat.dueCount),
      (4, 3, 1),
    );
    verify(media.resolveAllFromCache({_noFamily})).called(1);
    expect((await rowOf(_noFamily, LearningMode.family))!.stability, 4.2);
  });

  test('reminders count only the cards of each deck\'s active mode, without '
      'the species that have no answer in it', () async {
    await userDb.insert('deck_config', {
      'deck_id': _deckId,
      'learning_mode': LearningMode.family.storageValue,
    });
    await stats.insertOrUpdateFlashcardStats({
      reviewed(_noFamily, LearningMode.family),
      reviewed('discere:species:694', LearningMode.family),
      reviewed('discere:species:834', LearningMode.species),
    });

    expect(await answerableCards.reviewDatesOfCards(), [DateTime(2026, 9, 3)]);
  });

  test('batches of one initialize every species with an answer, however '
      'many without one sort first', () async {
    for (var batch = 0; batch < _sharks.length; batch++) {
      await review.initializeNextBatch(
        _deckId,
        _family,
        _familyModes,
        batchSize: 1,
      );
    }

    expect(await initializedIn(LearningMode.family), _sharks);
    expect(
      await modeStats.getUninitializedStats(
        _deckId,
        LearningMode.family,
        NameType.commonName,
        limit: 1,
        excludedSpeciesIds: _withoutAnswer,
      ),
      isEmpty,
    );
  });

  /// The great white alone in the first subdeck, the other two sharks in the
  /// second, which is switched off; the two species without a family answer
  /// in no subdeck.
  group('a switched-off subdeck', () {
    const greatWhite = 'discere:species:694';
    const switchedOff = {'discere:species:834', 'discere:species:847'};

    setUp(() async {
      await subdecks.writeStructure(
        _deckId,
        const SubdeckStructure(
          subdecks: [
            (id: 'l1', name: 'Level 1', learningMode: null),
            (id: 'l2', name: 'Level 2', learningMode: null),
          ],
          subdeckIdBySpeciesId: {
            greatWhite: 'l1',
            'discere:species:834': 'l2',
            'discere:species:847': 'l2',
          },
          subdeckIdByUnresolvedName: {},
        ),
      );
      await subdecks.setActiveSubdecks(_deckId, {'l1'});
    });

    test('holds no card: its species are neither initialized, counted nor '
        'handed out, while species in no subdeck are', () async {
      await review.initializeNextBatch(_deckId, _species, _speciesModes);
      await review.getFlashCardsForReview(_deckId, _species, _speciesModes);

      expect(await initializedIn(LearningMode.species), {
        greatWhite,
        ..._withoutAnswer,
      });
      final stat = await answerableCards.deckStat(_species);
      expect(
        (stat.totalCount, stat.uninitializedCount, stat.dueCount),
        (3, 0, 3),
      );
      verify(
        media.resolveAllFromCache({greatWhite, ..._withoutAnswer}),
      ).called(1);
    });

    test('adds to the species without an answer in family mode', () async {
      expect(
        await answerableCards.speciesWithoutCard(_deckId, _familyModes),
        {...switchedOff, ..._withoutAnswer},
      );
      await review.initializeNextBatch(_deckId, _family, _familyModes);
      expect(await initializedIn(LearningMode.family), {greatWhite});
    });

    test('keeps the rows of its species unchanged, and switching it back on '
        'carries on from them', () async {
      await stats.insertOrUpdateFlashcardStats({
        reviewed('discere:species:834', LearningMode.species),
      });

      await review.initializeNextBatch(_deckId, _species, _speciesModes);
      await review.getFlashCardsForReview(_deckId, _species, _speciesModes);
      final kept = await rowOf('discere:species:834', LearningMode.species);
      expect(kept!.nextReviewDate, DateTime(2026, 9, 3));
      expect((kept.stability, kept.difficulty), (4.2, 5.1));
      expect(
        (await rowOf('discere:species:847', LearningMode.species))!
            .nextReviewDate,
        isNull,
      );

      await subdecks.setActiveSubdecks(_deckId, {'l1', 'l2'});
      final stat = await answerableCards.deckStat(_species);
      // The three initialized above, and the reviewed one, due again.
      expect(
        (stat.totalCount, stat.uninitializedCount, stat.dueCount),
        (5, 1, 4),
      );
    });

    test('counts in no reminder', () async {
      await stats.insertOrUpdateFlashcardStats({
        reviewed(greatWhite, LearningMode.species),
        reviewed('discere:species:834', LearningMode.species),
      });

      expect(await answerableCards.reviewDatesOfCards(), [
        DateTime(2026, 9, 3),
      ]);
    });

    test('is left out of the active species', () async {
      expect(await answerableCards.activeSpecies(_deckId), {
        greatWhite,
        ..._withoutAnswer,
      });
    });
  });
  /// A family deck whose "corals" subdeck asks by genus: the great white and
  /// the blue shark asked by family, the hammerhead and both species without
  /// a family answer by genus — every species has an answer in its mode.
  group('a subdeck in another mode', () {
    const greatWhite = 'discere:species:694';
    const hammerhead = 'discere:species:847';
    const corals = {hammerhead, ..._withoutAnswer};

    setUp(() async {
      await subdecks.writeStructure(
        _deckId,
        SubdeckStructure(
          subdecks: const [
            (id: 'corals', name: 'Corals', learningMode: LearningMode.genus),
          ],
          subdeckIdBySpeciesId: {for (final id in corals) id: 'corals'},
          subdeckIdByUnresolvedName: const {},
        ),
      );
    });

    test('asks its species in its mode, the others in the deck\'s', () async {
      final modes = await answerableCards.learningModesOf(_family);

      expect(modes.speciesIn(LearningMode.genus, _sharks), {hammerhead});
      expect(modes.modeOf(greatWhite), LearningMode.family);
      expect(modes.modeOf(_noFamily), LearningMode.genus);
    });

    test('a species is a card when it has an answer in its own mode, '
        'whatever the deck\'s', () async {
      final modes = await answerableCards.learningModesOf(_family);

      expect(await answerableCards.speciesWithoutCard(_deckId, modes), isEmpty);
    });

    test('a species without an answer in its subdeck\'s mode is no card, '
        'though it has one in the deck\'s', () async {
      await subdecks.writeStructure(
        _deckId,
        const SubdeckStructure(
          subdecks: [
            (id: 'odd', name: 'Odd', learningMode: LearningMode.family),
          ],
          subdeckIdBySpeciesId: {_placeholderFamily: 'odd'},
          subdeckIdByUnresolvedName: {},
        ),
      );
      final modes = await answerableCards.learningModesOf(_species);

      expect(await answerableCards.speciesWithoutCard(_deckId, modes), {
        _placeholderFamily,
      });
    });

    test('counts each species in its own mode, not the rows its species '
        'keep of the deck\'s mode', () async {
      await stats.insertOrUpdateFlashcardStats({
        reviewed(greatWhite, LearningMode.family),
        reviewed(_noFamily, LearningMode.genus),
        // Left from when the deck asked every species by family.
        reviewed(hammerhead, LearningMode.family),
        reviewed(_placeholderFamily, LearningMode.family),
      });

      final stat = await answerableCards.deckStat(_family);

      expect(
        (stat.totalCount, stat.uninitializedCount, stat.dueCount),
        (5, 3, 2),
      );
    });
  });
}
