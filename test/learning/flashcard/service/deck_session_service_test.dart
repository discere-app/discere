import 'package:discere/catalog/model/classification.dart';
import 'package:discere/catalog/model/picture.dart';
import 'package:discere/catalog/model/species.dart';
import 'package:discere/catalog/model/species_with_local_images.dart';
import 'package:discere/enrichment/queue/model/deck_enrichment_info.dart';
import 'package:discere/enrichment/queue/model/enrichment_job.dart';
import 'package:discere/enrichment/queue/service/inat_enrichment_queue_service.dart';
import 'package:discere/learning/flashcard/answer_options_presenter.dart';
import 'package:discere/learning/flashcard/service/deck_session_service.dart';
import 'package:discere/learning/flashcard/service/fsrs_service.dart';
import 'package:discere/learning/flashcard/service/multiple_choice_distractor_pool_service.dart';
import 'package:discere/learning/model/base_deck.dart';
import 'package:discere/learning/model/deck_config.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/flashcard_stat.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/name_type.dart';
import 'package:discere/learning/model/review_mode.dart';
import 'package:discere/learning/model/subdeck.dart';
import 'package:discere/shared/model/language.dart';
import 'package:discere/shared/persistence/user_data_writes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mockito/mockito.dart';

import '../../../mocks.mocks.dart';
import '../../../support/answerable_cards_in_deck_mode.dart';

/// Records which species a pool was actually built for, so a test can say
/// whether loading a session built any pools at all.
class _CountingPoolService extends Fake
    implements MultipleChoiceDistractorPoolService {
  final List<String> builtScopes = [];

  @override
  Future<List<String>> buildPool({
    required Species currentSpecies,
    required List<Species> deckSpecies,
    required LearningMode learningMode,
    required Language language,
    required NameType nameType,
    int minimumDistinctNames = AnswerOptionsPresenter.minimumPoolSize,
  }) async {
    builtScopes.add(currentSpecies.id);
    return const ['one', 'two', 'three'];
  }
}

class FakeEnrichmentQueueService extends Fake
    implements INatEnrichmentQueueService {
  FakeEnrichmentQueueService({
    this.imageStagesComplete = true,
    this.pendingCommonNames = const {},
  });

  final bool imageStagesComplete;
  final Set<String> pendingCommonNames;

  @override
  DeckEnrichmentInfo deckInfo(String deckId) => DeckEnrichmentInfo(
    status: imageStagesComplete
        ? EnrichmentJobStatus.completed
        : EnrichmentJobStatus.runningForeground,
    lastCompletedAt: null,
    lastAttemptedAt: null,
    imageStagesComplete: imageStagesComplete,
  );

  @override
  Future<Set<String>> pendingCommonNameSpeciesIds(
    Set<String> speciesIds,
  ) async => pendingCommonNames.intersection(speciesIds);
}

Species _species(String id, {String genus = 'Carcharodon'}) {
  return Species(
    id,
    id,
    'fishbase',
    'epithet-$id',
    const {},
    Classification(
      genus,
      const {},
      null,
      'Lamnidae',
      const {},
      'Lamniformes',
      const {},
      'Chondrichthyes',
      const {},
      null,
      genusId: 'genus-$genus',
      familyId: 'family-1',
      orderId: 'order-1',
      classId: 'class-1',
    ),
    const [],
  );
}

SpeciesWithLocalImages _card(String id, {bool hasImage = true}) {
  return SpeciesWithLocalImages(_species(id), [
    if (hasImage)
      LocalPicture(
        Picture(id: 'pic-$id', species: id, origin: 'inaturalist', isUsable: 1),
        '/tmp/$id.jpg',
      ),
  ]);
}

BaseDeck _deck() => BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockFlashcardReviewService flashcardReviewService;
  late MockDecksService decksService;
  late MockAnswerableCardsService answerableCards;

  setUp(() {
    flashcardReviewService = MockFlashcardReviewService();
    decksService = MockDecksService();
    answerableCards = answerableCardsInDeckMode();
  });

  DeckSessionService buildService({
    required INatEnrichmentQueueService enrichmentQueueService,
    MultipleChoiceDistractorPoolService? distractorPoolService,
  }) {
    return DeckSessionService(
      flashcardReviewService: flashcardReviewService,
      decksService: decksService,
      answerableCards: answerableCards,
      enrichmentQueueService: enrichmentQueueService,
      distractorPoolService:
          distractorPoolService ??
          MultipleChoiceDistractorPoolService(
            taxonomyRepository: MockTaxonomyRepository(),
          ),
          userDataWrites: UserDataWrites(),
    );
  }

  group('loadSessionData', () {
    test('skips distractor pool computation in flip mode', () async {
      when(
        flashcardReviewService.getFlashCardsForReview('deck-1', any, any),
      ).thenAnswer((_) async => [_card('sp1')]);

      final service = buildService(
        enrichmentQueueService: FakeEnrichmentQueueService(),
      );
      final data = await service.loadSessionData(
        deck: _deck(),
        config: const DeckConfig(deckId: 'deck-1'),
      );

      expect(data.distractorPools, isNull);
      expect(data.reviewableCards, hasLength(1));
      verifyNever(decksService.getSpeciesByDeckId(any));
    });

    test(
      'hands multiple choice its pools without building any of them yet',
      () async {
        final deckSpecies = [_species('sp1'), _species('sp2', genus: 'Isurus')];
        when(
          decksService.getSpeciesByDeckId('deck-1'),
        ).thenAnswer((_) async => deckSpecies);
        when(
          flashcardReviewService.getFlashCardsForReview('deck-1', any, any),
        ).thenAnswer((_) async => [_card('sp1')]);
        final poolService = _CountingPoolService();

        final service = buildService(
          enrichmentQueueService: FakeEnrichmentQueueService(),
          distractorPoolService: poolService,
        );
        final data = await service.loadSessionData(
          deck: _deck(),
          config: const DeckConfig(
            deckId: 'deck-1',
            reviewMode: ReviewMode.multipleChoice,
          ),
        );

        // Opening a deck must not pay for the scopes of cards the user may
        // never reach — the pools build per scope on first use.
        expect(data.distractorPools, isNotNull);
        expect(poolService.builtScopes, isEmpty);

        expect(
          await data.distractorPools!.poolFor(deckSpecies.first),
          isNotEmpty,
        );
        expect(poolService.builtScopes, ['sp1']);
      },
    );

    test(
      'hides cards without a local image while image stages are incomplete',
      () async {
        when(flashcardReviewService.getFlashCardsForReview('deck-1', any, any)).thenAnswer(
          (_) async => [_card('sp1', hasImage: false), _card('sp2')],
        );

        final service = buildService(
          enrichmentQueueService: FakeEnrichmentQueueService(
            imageStagesComplete: false,
          ),
        );
        final data = await service.loadSessionData(
          deck: _deck(),
          config: const DeckConfig(deckId: 'deck-1'),
        );

        expect(data.reviewableCards.map((c) => c.species.id), ['sp2']);
        expect(data.isWaitingForImages, isFalse);
      },
    );

    test(
      'reports isWaitingForImages when every due card lacks a local image',
      () async {
        when(flashcardReviewService.getFlashCardsForReview('deck-1', any, any)).thenAnswer(
          (_) async => [_card('sp1', hasImage: false)],
        );

        final service = buildService(
          enrichmentQueueService: FakeEnrichmentQueueService(
            imageStagesComplete: false,
          ),
        );
        final data = await service.loadSessionData(
          deck: _deck(),
          config: const DeckConfig(deckId: 'deck-1'),
        );

        expect(data.reviewableCards, isEmpty);
        expect(data.isWaitingForImages, isTrue);
        expect(data.awaitingImageCards, hasLength(1));
      },
    );

    test(
      'only queries pending common names for species + commonName mode',
      () async {
        when(
          flashcardReviewService.getFlashCardsForReview('deck-1', any, any),
        ).thenAnswer((_) async => [_card('sp1')]);

        final service = buildService(
          enrichmentQueueService: FakeEnrichmentQueueService(
            pendingCommonNames: {'sp1'},
          ),
        );

        final speciesModeData = await service.loadSessionData(
          deck: _deck(),
          config: const DeckConfig(
            deckId: 'deck-1',
            learningMode: LearningMode.species,
            nameType: NameType.commonName,
          ),
        );
        expect(speciesModeData.pendingCommonNameSpeciesIds, {'sp1'});

        final genusModeData = await service.loadSessionData(
          deck: _deck(),
          config: const DeckConfig(
            deckId: 'deck-1',
            learningMode: LearningMode.genus,
            nameType: NameType.commonName,
          ),
        );
        expect(genusModeData.pendingCommonNameSpeciesIds, isEmpty);
      },
    );

    test('queries pending common names only for the cards asking for the '
        'species', () async {
      const config = DeckConfig(
        deckId: 'deck-1',
        learningMode: LearningMode.genus,
      );
      when(answerableCards.learningModesOf(config)).thenAnswer(
        (_) async => DeckLearningModes.of(
          LearningMode.genus,
          subdecks: const [
            Subdeck(
              deckId: 'deck-1',
              id: 'by-species',
              name: 'By species',
              sortOrder: 0,
              isActive: true,
              learningMode: LearningMode.species,
            ),
          ],
          subdeckIdBySpeciesId: const {'sp2': 'by-species'},
        ),
      );
      when(
        flashcardReviewService.getFlashCardsForReview('deck-1', any, any),
      ).thenAnswer((_) async => [_card('sp1'), _card('sp2')]);

      final service = buildService(
        enrichmentQueueService: FakeEnrichmentQueueService(
          pendingCommonNames: {'sp1', 'sp2'},
        ),
      );
      final data = await service.loadSessionData(deck: _deck(), config: config);

      expect(data.pendingCommonNameSpeciesIds, {'sp2'});
    });
  });

  group('gradeCard', () {
    test('requeues cards still in learning/relearning', () async {
      when(
        flashcardReviewService.reviewCard(
          'sp1',
          'deck-1',
          any,
          any,
          ReviewGrade.again,
        ),
      ).thenAnswer(
        (_) async => FlashcardStat(
          speciesId: 'sp1',
          deckId: 'deck-1',
          cardState: CardState.learning,
        ),
      );

      final service = buildService(
        enrichmentQueueService: FakeEnrichmentQueueService(),
      );
      final result = await service.gradeCard(
        speciesId: 'sp1',
        deckId: 'deck-1',
        config: const DeckConfig(deckId: 'deck-1'),
        learningModes: const DeckLearningModes.uniform(LearningMode.species),
        grade: ReviewGrade.again,
      );

      expect(result.cardState, CardState.learning);
      expect(result.shouldRequeue, isTrue);
    });

    test('does not requeue a card back in normal review', () async {
      when(
        flashcardReviewService.reviewCard(
          'sp1',
          'deck-1',
          any,
          any,
          ReviewGrade.good,
        ),
      ).thenAnswer(
        (_) async => FlashcardStat(
          speciesId: 'sp1',
          deckId: 'deck-1',
          cardState: CardState.review,
        ),
      );

      final service = buildService(
        enrichmentQueueService: FakeEnrichmentQueueService(),
      );
      final result = await service.gradeCard(
        speciesId: 'sp1',
        deckId: 'deck-1',
        config: const DeckConfig(deckId: 'deck-1'),
        learningModes: const DeckLearningModes.uniform(LearningMode.species),
        grade: ReviewGrade.good,
      );

      expect(result.shouldRequeue, isFalse);
    });
  });

  group('photo gaps', () {
    test('getUnacknowledgedPhotoGaps asks for the ids outside switched-off '
        'subdecks, not for the deck\'s species', () async {
      when(
        answerableCards.activeSpecies('deck-1'),
      ).thenAnswer((_) async => {'sp1', 'sp2'});
      when(
        flashcardReviewService.getUnacknowledgedPhotoGaps('deck-1', {'sp1', 'sp2'}),
      ).thenAnswer((_) async => [_card('sp1', hasImage: false)]);

      final service = buildService(
        enrichmentQueueService: FakeEnrichmentQueueService(),
      );
      final gaps = await service.getUnacknowledgedPhotoGaps('deck-1');

      expect(gaps.map((c) => c.species.id), ['sp1']);
      // The whole point: an id lookup, not the deck's taxonomy. Loading the
      // species to read an id off each one is what this check used to cost.
      verifyNever(decksService.getSpeciesByDeckId(any));
    });

    test('removeSpeciesAndAcknowledgeGaps removes then acknowledges', () async {
      when(
        decksService.removeSpeciesFromDeck('deck-1', 'sp1'),
      ).thenAnswer((_) async {});
      when(
        flashcardReviewService.acknowledgePhotoGaps('deck-1', {'sp2'}),
      ).thenAnswer((_) async {});

      final service = buildService(
        enrichmentQueueService: FakeEnrichmentQueueService(),
      );
      await service.removeSpeciesAndAcknowledgeGaps(
        deckId: 'deck-1',
        toRemove: {'sp1'},
        toAcknowledge: {'sp2'},
      );

      verify(decksService.removeSpeciesFromDeck('deck-1', 'sp1')).called(1);
      verify(flashcardReviewService.acknowledgePhotoGaps('deck-1', {'sp2'})).called(1);
    });

    test(
      'removeSpeciesAndAcknowledgeGaps skips acknowledging when nothing to keep',
      () async {
        when(
          decksService.removeSpeciesFromDeck('deck-1', 'sp1'),
        ).thenAnswer((_) async {});

        final service = buildService(
          enrichmentQueueService: FakeEnrichmentQueueService(),
        );
        await service.removeSpeciesAndAcknowledgeGaps(
          deckId: 'deck-1',
          toRemove: {'sp1'},
          toAcknowledge: {},
        );

        verifyNever(flashcardReviewService.acknowledgePhotoGaps(any, any));
      },
    );
  });
}
