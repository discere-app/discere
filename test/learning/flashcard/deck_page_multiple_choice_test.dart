import 'dart:async';

import 'package:discere/catalog/model/classification.dart';
import 'package:discere/catalog/model/picture.dart';
import 'package:discere/catalog/model/species.dart';
import 'package:discere/catalog/model/species_with_local_images.dart';
import 'package:discere/catalog/service/watchlist_service.dart';
import 'package:discere/enrichment/queue/model/deck_enrichment_info.dart';
import 'package:discere/enrichment/queue/model/deck_enrichment_state.dart';
import 'package:discere/enrichment/queue/model/enrichment_job.dart';
import 'package:discere/enrichment/queue/model/inat_enrichment_status.dart';
import 'package:discere/enrichment/queue/service/inat_enrichment_queue_service.dart';
import 'package:discere/l10n/app_localizations.dart';
import 'package:discere/learning/flashcard/deck_page.dart';
import 'package:discere/learning/flashcard/flashcard_buttons.dart';
import 'package:discere/learning/flashcard/flashcard_multiple_choice_front.dart';
import 'package:discere/learning/flashcard/service/deck_session_service.dart';
import 'package:discere/learning/flashcard/service/flashcard_review_service.dart';
import 'package:discere/learning/flashcard/service/fsrs_service.dart';
import 'package:discere/learning/flashcard/service/multiple_choice_distractor_pool_service.dart';
import 'package:discere/learning/model/base_deck.dart';
import 'package:discere/learning/model/deck_config.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/deck_stat.dart';
import 'package:discere/learning/model/flashcard_stat.dart';
import 'package:discere/learning/model/review_mode.dart';
import 'package:discere/learning/service/decks_service.dart';
import 'package:discere/learning/service/flashcard_service.dart';
import 'package:discere/shared/l10n/app_localizations_delegates.dart';
import 'package:discere/shared/persistence/user_data_writes.dart';
import 'package:discere/shared/service/host_cooldown_tracker.dart';
import 'package:discere/shared/service/notification_service.dart';
import 'package:discere/shared/service/user_preferences_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mockito/mockito.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../mocks.mocks.dart';
import '../../support/answerable_cards_in_deck_mode.dart';

/// Covers two DeckPageState (lib/learning/flashcard/deck_page.dart) behaviors
/// that had no test coverage: the per-card fallback from multiple-choice to
/// flip mode when a card lacks enough distinct distractors, together with the
/// notice such a card shows, and the interaction between multiple-choice
/// auto-grading and the learning/relearning re-queue in _gradeCurrentCard.
/// Alongside them, how grading moves through a session: a rating tapped
/// twice counts once, and notifications are rescheduled once per session.
class TestFlashcardService extends Fake implements FlashcardService {
  TestFlashcardService({required this.deckConfig});

  final DeckConfig deckConfig;
  int rescheduleNotificationsCallCount = 0;

  @override
  Future<DeckConfig> getDeckConfig(String deckId) async => deckConfig;

  @override
  Future<DeckStat> getDeckStat(String deckId) async => DeckStat(1, 0, 0);

  @override
  Future<void> rescheduleNotifications({
    String? notificationTitle,
    String Function(int count)? notificationBodyBuilder,
  }) async {
    rescheduleNotificationsCallCount++;
  }
}

class TestFlashcardReviewService extends Fake
    implements FlashcardReviewService {
  TestFlashcardReviewService({
    required this.flashcards,
    this.cardStatesBySpecies = const {},
  });

  final List<SpeciesWithLocalImages> flashcards;

  /// Per-species sequence of card states returned by successive reviewCard
  /// calls for that species (e.g. relearning first, then review). The last
  /// entry repeats for any call beyond the sequence's length.
  final Map<String, List<CardState>> cardStatesBySpecies;

  final List<(String speciesId, ReviewGrade grade)> reviews = [];
  final Map<String, int> _reviewCallCounts = {};

  @override
  Future<List<SpeciesWithLocalImages>> getFlashCardsForReview(
    String deckId,
    DeckConfig config,
    DeckLearningModes learningModes,
  ) async => flashcards;

  // Shown under the rating buttons in flip mode; loaded once per card.
  @override
  Future<Map<ReviewGrade, String>> getPreviewIntervals(
    String speciesId,
    String deckId,
    DeckConfig config,
    DeckLearningModes learningModes,
  ) async => const {
    ReviewGrade.again: '1m',
    ReviewGrade.hard: '10m',
    ReviewGrade.good: '1d',
    ReviewGrade.easy: '4d',
  };

  @override
  Future<FlashcardStat> reviewCard(
    String speciesId,
    String deckId,
    DeckConfig config,
    DeckLearningModes learningModes,
    ReviewGrade grade,
  ) async {
    reviews.add((speciesId, grade));
    final states = cardStatesBySpecies[speciesId] ?? const [CardState.review];
    final callIndex = _reviewCallCounts[speciesId] ?? 0;
    _reviewCallCounts[speciesId] = callIndex + 1;
    final state = callIndex < states.length ? states[callIndex] : states.last;
    return FlashcardStat(
      speciesId: speciesId,
      deckId: deckId,
      cardState: state,
    );
  }

  @override
  Future<List<SpeciesWithLocalImages>> getUnacknowledgedPhotoGaps(
    String deckId,
    Set<String> speciesIds,
  ) async => const [];

  @override
  Future<void> acknowledgePhotoGaps(
    String deckId,
    Set<String> speciesIds,
  ) async {}
}

/// Holds every grading write open until [release], so a test can tap again
/// while the page is still grading the first tap's card.
class _GatedFlashcardReviewService extends TestFlashcardReviewService {
  _GatedFlashcardReviewService({required super.flashcards});

  final _gate = Completer<void>();

  void release() => _gate.complete();

  @override
  Future<FlashcardStat> reviewCard(
    String speciesId,
    String deckId,
    DeckConfig config,
    DeckLearningModes learningModes,
    ReviewGrade grade,
  ) async {
    final stat = await super.reviewCard(
      speciesId,
      deckId,
      config,
      learningModes,
      grade,
    );
    await _gate.future;
    return stat;
  }
}

class TestINatEnrichmentQueueService extends ChangeNotifier
    implements INatEnrichmentQueueService {
  @override
  INatEnrichmentStatus get status => INatEnrichmentStatus.idle;

  @override
  HostCooldownSnapshot? get activeCooldown => null;

  @override
  Future<bool> get isForegroundServiceRunning async => false;

  @override
  Future<Set<String>> pendingCommonNameSpeciesIds(Set<String> speciesIds) async {
    return {};
  }

  @override
  DeckEnrichmentInfo deckInfo(String deckId) => const DeckEnrichmentInfo(
    status: EnrichmentJobStatus.completed,
    state: DeckEnrichmentState.done,
    lastCompletedAt: null,
    lastAttemptedAt: null,
  );

  @override
  Future<void> scheduleDeckEnrichment(
    List<String> deckIds, {
    bool includeINatPhotos = true,
    bool includeCommonNames = true,
    Map<String, String?> coverImageUrlsByDeckId = const {},
    Map<String, List<String>> unresolvedNamesByDeckId = const {},
    bool waitForForegroundIdle = false,
  }) async {}

  @override
  void cancelDeckEnrichment(String deckId) {}

  @override
  Future<int> countStaleBaseSpeciesGlobally() async => 0;

  @override
  Future<void> refreshStaleBaseImages(String deckId) async {}

  @override
  Future<void> shutdown() async {}

  @override
  Future<void> refreshAllStaleBaseImages() async {}

  @override
  Future<void> retriggerBaseEnrichment(String deckId) async {}

  @override
  Future<void> initialize() async {}

  @override
  Future<void> enterInteractivePriorityMode() async {}

  @override
  Future<void> leaveInteractivePriorityMode() async {}
}

Species _species(
  String id,
  String genus,
  String epithet, {
  String family = 'Family',
  String order = 'Order',
  String classType = 'Class',
  String? genusId,
  String? familyId,
  String? orderId,
  String? classId,
}) {
  return Species(
    id,
    id,
    'fishbase',
    epithet,
    const {},
    Classification(
      genus,
      const {},
      null,
      family,
      const {},
      order,
      const {},
      classType,
      const {},
      null,
      genusId: genusId,
      familyId: familyId,
      orderId: orderId,
      classId: classId,
    ),
    const [],
  );
}

// Binomial name ("$genus $epithet") is used because commonNames is empty
// above, so FlashcardSpeciesPresenter falls back to the scientific name —
// giving each test species a deterministic, distinct primary name without
// needing a Language-keyed common-name map.
SpeciesWithLocalImages _flashcard(
  String id,
  String genus,
  String epithet, {
  String family = 'Family',
  String order = 'Order',
  String classType = 'Class',
  String? genusId,
  String? familyId,
  String? orderId,
  String? classId,
}) {
  return SpeciesWithLocalImages(
    _species(
      id,
      genus,
      epithet,
      family: family,
      order: order,
      classType: classType,
      genusId: genusId,
      familyId: familyId,
      orderId: orderId,
      classId: classId,
    ),
    [
      LocalPicture(
        Picture(id: 'pic-$id', species: id, origin: 'inaturalist', isUsable: 1),
        '/tmp/$id.jpg',
      ),
    ],
  );
}

const _flipFallbackNotice = 'Too few answer options – this card is flipped '
    'instead.';

Widget _buildApp(
  Widget home, {
  required FlashcardService flashcardService,
  required FlashcardReviewService flashcardReviewService,
  required DecksService decksService,
  required INatEnrichmentQueueService enrichmentQueueService,
  required WatchlistService watchlistService,
  required UserPreferencesService userPreferencesService,
}) {
  return MultiProvider(
    providers: [
      Provider<FlashcardService>.value(value: flashcardService),
      ChangeNotifierProvider<DecksService>.value(value: decksService),
      ChangeNotifierProvider<INatEnrichmentQueueService>.value(
        value: enrichmentQueueService,
      ),
      ChangeNotifierProvider<WatchlistService>.value(value: watchlistService),
      ChangeNotifierProvider<UserPreferencesService>.value(
        value: userPreferencesService,
      ),
      Provider<NotificationService>.value(value: NotificationService()),
      Provider<DeckSessionService>.value(
        value: DeckSessionService(
          flashcardReviewService: flashcardReviewService,
          decksService: decksService,
          answerableCards: answerableCardsInDeckMode(),
          enrichmentQueueService: enrichmentQueueService,
          distractorPoolService: MultipleChoiceDistractorPoolService(
            taxonomyRepository: MockTaxonomyRepository(),
          ),
          userDataWrites: UserDataWrites(),
        ),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: home,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late MockDecksService decksService;
  late WatchlistService watchlistService;
  late UserPreferencesService userPreferencesService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'has_seen_flashcard_tutorial': true,
      'has_seen_flashcard_tutorial_multiple_choice': true,
    });
    final prefs = await SharedPreferences.getInstance();
    decksService = MockDecksService();
    watchlistService = WatchlistService(prefs);
    userPreferencesService = UserPreferencesService(prefs);
  });

  testWidgets(
    'falls back to flip mode for a card whose deck lacks enough distinct '
    'names for multiple choice, even though the deck is configured for it',
    (tester) async {
      // Only 2 distinct names in the whole deck — buildOptions needs 4
      // (1 correct + 3 distractors) and returns null below that.
      final deckSpecies = [
        _species('sp1', 'Genus1', 'one'),
        _species('sp2', 'Genus2', 'two'),
      ];
      when(
        decksService.getSpeciesByDeckId('deck-1'),
      ).thenAnswer((_) async => deckSpecies);

      final flashcardService = TestFlashcardService(
        deckConfig: DeckConfig(
          deckId: 'deck-1',
          reviewMode: ReviewMode.multipleChoice,
        ),
      );
      final flashcardReviewService = TestFlashcardReviewService(
        flashcards: [_flashcard('sp1', 'Genus1', 'one')],
      );

      await tester.pumpWidget(
        _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          flashcardService: flashcardService,
          flashcardReviewService: flashcardReviewService,
          decksService: decksService,
          enrichmentQueueService: TestINatEnrichmentQueueService(),
          watchlistService: watchlistService,
          userPreferencesService: userPreferencesService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FlashcardMultipleChoiceFront), findsNothing);
      expect(find.byType(FlashcardButtons), findsOneWidget);
      expect(find.text(_flipFallbackNotice), findsOneWidget);
    },
  );

  testWidgets(
    'a flip deck shows no fallback notice, even with too few names for '
    'multiple choice',
    (tester) async {
      when(decksService.getSpeciesByDeckId('deck-1')).thenAnswer(
        (_) async => [
          _species('sp1', 'Genus1', 'one'),
          _species('sp2', 'Genus2', 'two'),
        ],
      );

      await tester.pumpWidget(
        _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          flashcardService: TestFlashcardService(
            deckConfig: DeckConfig(deckId: 'deck-1', reviewMode: ReviewMode.flip),
          ),
          flashcardReviewService: TestFlashcardReviewService(
            flashcards: [_flashcard('sp1', 'Genus1', 'one')],
          ),
          decksService: decksService,
          enrichmentQueueService: TestINatEnrichmentQueueService(),
          watchlistService: watchlistService,
          userPreferencesService: userPreferencesService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FlashcardButtons), findsOneWidget);
      expect(find.text(_flipFallbackNotice), findsNothing);
    },
  );

  testWidgets(
    'shows multiple choice for a card with enough distinct deck names',
    (tester) async {
      final deckSpecies = [
        _species('sp1', 'Genus1', 'one'),
        _species('sp2', 'Genus2', 'two'),
        _species('sp3', 'Genus3', 'three'),
        _species('sp4', 'Genus4', 'four'),
      ];
      when(
        decksService.getSpeciesByDeckId('deck-1'),
      ).thenAnswer((_) async => deckSpecies);

      final flashcardService = TestFlashcardService(
        deckConfig: DeckConfig(
          deckId: 'deck-1',
          reviewMode: ReviewMode.multipleChoice,
        ),
      );
      final flashcardReviewService = TestFlashcardReviewService(
        flashcards: [_flashcard('sp1', 'Genus1', 'one')],
      );

      await tester.pumpWidget(
        _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          flashcardService: flashcardService,
          flashcardReviewService: flashcardReviewService,
          decksService: decksService,
          enrichmentQueueService: TestINatEnrichmentQueueService(),
          watchlistService: watchlistService,
          userPreferencesService: userPreferencesService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FlashcardMultipleChoiceFront), findsOneWidget);
      expect(find.byType(FlashcardButtons), findsNothing);
      expect(find.text('Genus1 one'), findsOneWidget);
      expect(find.text(_flipFallbackNotice), findsNothing);
    },
  );

  testWidgets(
    'prefers taxonomically close deck species as multiple-choice distractors',
    (tester) async {
      const family = 'Lamnidae';
      const order = 'Lamniformes';
      const classType = 'Chondrichthyes';
      final deckSpecies = [
        _species(
          'sp1',
          'Carcharodon',
          'carcharias',
          family: family,
          order: order,
          classType: classType,
          genusId: 'g1',
          familyId: 'f1',
          orderId: 'o1',
          classId: 'c1',
        ),
        _species(
          'sp2',
          'Carcharodon',
          'hubbelli',
          family: family,
          order: order,
          classType: classType,
          genusId: 'g1',
          familyId: 'f1',
          orderId: 'o1',
          classId: 'c1',
        ),
        _species(
          'sp3',
          'Carcharodon',
          'plicatilis',
          family: family,
          order: order,
          classType: classType,
          genusId: 'g1',
          familyId: 'f1',
          orderId: 'o1',
          classId: 'c1',
        ),
        _species(
          'sp4',
          'Carcharodon',
          'other',
          family: family,
          order: order,
          classType: classType,
          genusId: 'g1',
          familyId: 'f1',
          orderId: 'o1',
          classId: 'c1',
        ),
        // Taxonomically unrelated deck species — different genus, family,
        // order, and class entirely — must never be picked as distractors
        // for sp1 once its own genus already has enough congeners.
        _species(
          'sp5',
          'Amphiprion',
          'ocellaris',
          family: 'Pomacentridae',
          order: 'Perciformes',
          classType: 'Actinopterygii',
          genusId: 'g2',
          familyId: 'f2',
          orderId: 'o2',
          classId: 'c2',
        ),
        _species(
          'sp6',
          'Chelonia',
          'mydas',
          family: 'Cheloniidae',
          order: 'Testudines',
          classType: 'Reptilia',
          genusId: 'g3',
          familyId: 'f3',
          orderId: 'o3',
          classId: 'c3',
        ),
        _species(
          'sp7',
          'Acropora',
          'palmata',
          family: 'Acroporidae',
          order: 'Scleractinia',
          classType: 'Anthozoa',
          genusId: 'g4',
          familyId: 'f4',
          orderId: 'o4',
          classId: 'c4',
        ),
      ];
      when(
        decksService.getSpeciesByDeckId('deck-1'),
      ).thenAnswer((_) async => deckSpecies);

      final flashcardService = TestFlashcardService(
        deckConfig: DeckConfig(
          deckId: 'deck-1',
          reviewMode: ReviewMode.multipleChoice,
        ),
      );
      final flashcardReviewService = TestFlashcardReviewService(
        flashcards: [
          _flashcard(
            'sp1',
            'Carcharodon',
            'carcharias',
            family: family,
            order: order,
            classType: classType,
            genusId: 'g1',
            familyId: 'f1',
            orderId: 'o1',
            classId: 'c1',
          ),
        ],
      );

      await tester.pumpWidget(
        _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          flashcardService: flashcardService,
          flashcardReviewService: flashcardReviewService,
          decksService: decksService,
          enrichmentQueueService: TestINatEnrichmentQueueService(),
          watchlistService: watchlistService,
          userPreferencesService: userPreferencesService,
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(FlashcardMultipleChoiceFront), findsOneWidget);
      // sp1's genus already has exactly 3 other congeneric species in the
      // deck (the minimum buildOptions needs), so those fill every
      // distractor slot and the unrelated clownfish/turtle/coral never
      // appear as options.
      expect(find.text('Carcharodon hubbelli'), findsOneWidget);
      expect(find.text('Carcharodon plicatilis'), findsOneWidget);
      expect(find.text('Carcharodon other'), findsOneWidget);
      expect(find.text('Amphiprion ocellaris'), findsNothing);
      expect(find.text('Chelonia mydas'), findsNothing);
      expect(find.text('Acropora palmata'), findsNothing);
    },
  );

  testWidgets(
    'grading via a multiple-choice tap re-queues a relearning card, which '
    'then reappears in multiple-choice mode again',
    (tester) async {
      final deckSpecies = [
        _species('sp1', 'Genus1', 'one'),
        _species('sp2', 'Genus2', 'two'),
        _species('sp3', 'Genus3', 'three'),
        _species('sp4', 'Genus4', 'four'),
      ];
      when(
        decksService.getSpeciesByDeckId('deck-1'),
      ).thenAnswer((_) async => deckSpecies);

      final flashcardService = TestFlashcardService(
        deckConfig: DeckConfig(
          deckId: 'deck-1',
          reviewMode: ReviewMode.multipleChoice,
        ),
      );
      final flashcardReviewService = TestFlashcardReviewService(
        flashcards: [_flashcard('sp1', 'Genus1', 'one')],
        cardStatesBySpecies: {
          'sp1': [CardState.relearning, CardState.review],
        },
      );

      await tester.pumpWidget(
        _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          flashcardService: flashcardService,
          flashcardReviewService: flashcardReviewService,
          decksService: decksService,
          enrichmentQueueService: TestINatEnrichmentQueueService(),
          watchlistService: watchlistService,
          userPreferencesService: userPreferencesService,
        ),
      );
      await tester.pumpAndSettle();

      // First pass: tapping the correct option grades immediately.
      await tester.tap(find.text('Genus1 one'));
      await tester.pump();

      expect(flashcardReviewService.reviews, [('sp1', ReviewGrade.good)]);

      // Wait for the reveal delay, then advance.
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();

      // cardState was relearning, so the same card was re-queued and shows
      // again in multiple-choice mode rather than ending the session.
      expect(find.byType(FlashcardMultipleChoiceFront), findsOneWidget);
      expect(find.text('Genus1 one'), findsOneWidget);

      // Second pass: grading the requeued card again.
      await tester.tap(find.text('Genus1 one'));
      await tester.pump();

      expect(flashcardReviewService.reviews, [
        ('sp1', ReviewGrade.good),
        ('sp1', ReviewGrade.good),
      ]);
    },
  );

  testWidgets(
    'reschedules notifications once when the session ends, not per graded card',
    (tester) async {
      final deckSpecies = [
        _species('sp1', 'Genus1', 'one'),
        _species('sp2', 'Genus2', 'two'),
      ];
      when(
        decksService.getSpeciesByDeckId('deck-1'),
      ).thenAnswer((_) async => deckSpecies);

      final flashcardService = TestFlashcardService(
        deckConfig: DeckConfig(deckId: 'deck-1', reviewMode: ReviewMode.flip),
      );
      final flashcardReviewService = TestFlashcardReviewService(
        flashcards: [
          _flashcard('sp1', 'Genus1', 'one'),
          _flashcard('sp2', 'Genus2', 'two'),
        ],
      );

      await tester.pumpWidget(
        _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          flashcardService: flashcardService,
          flashcardReviewService: flashcardReviewService,
          decksService: decksService,
          enrichmentQueueService: TestINatEnrichmentQueueService(),
          watchlistService: watchlistService,
          userPreferencesService: userPreferencesService,
        ),
      );
      await tester.pumpAndSettle();

      // Grade both cards in the session via the "Easy" flip-mode button.
      await tester.tap(find.byIcon(Icons.thumb_up_rounded));
      await tester.pumpAndSettle();
      expect(flashcardReviewService.reviews, hasLength(1));
      expect(flashcardService.rescheduleNotificationsCallCount, 0);

      await tester.tap(find.byIcon(Icons.thumb_up_rounded));
      await tester.pumpAndSettle();
      expect(flashcardReviewService.reviews, hasLength(2));
      expect(
        flashcardService.rescheduleNotificationsCallCount,
        0,
        reason: 'must not reschedule after every single graded card',
      );

      // Leaving the review session (DeckPage disposed) reschedules once.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(flashcardService.rescheduleNotificationsCallCount, 1);
    },
  );

  testWidgets(
    'a rating tapped twice grades the card once and moves on by exactly one '
    'card, whose own rating then counts',
    (tester) async {
      when(decksService.getSpeciesByDeckId('deck-1')).thenAnswer(
        (_) async => [
          _species('sp1', 'Genus1', 'one'),
          _species('sp2', 'Genus2', 'two'),
          _species('sp3', 'Genus3', 'three'),
        ],
      );
      final flashcardReviewService = _GatedFlashcardReviewService(
        flashcards: [
          _flashcard('sp1', 'Genus1', 'one'),
          _flashcard('sp2', 'Genus2', 'two'),
          _flashcard('sp3', 'Genus3', 'three'),
        ],
      );

      await tester.pumpWidget(
        _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          flashcardService: TestFlashcardService(
            deckConfig: DeckConfig(deckId: 'deck-1', reviewMode: ReviewMode.flip),
          ),
          flashcardReviewService: flashcardReviewService,
          decksService: decksService,
          enrichmentQueueService: TestINatEnrichmentQueueService(),
          watchlistService: watchlistService,
          userPreferencesService: userPreferencesService,
        ),
      );
      await tester.pumpAndSettle();

      // The second tap comes while the first one's grading is still being
      // written, so the first card is still the current one.
      await tester.tap(find.byIcon(Icons.thumb_up_rounded));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.thumb_up_rounded));
      await tester.pump();
      flashcardReviewService.release();
      await tester.pumpAndSettle();

      expect(flashcardReviewService.reviews, [('sp1', ReviewGrade.easy)]);
      expect(find.byKey(const ValueKey('flashcard_1')), findsOneWidget);

      await tester.tap(find.byIcon(Icons.thumb_up_rounded));
      await tester.pumpAndSettle();

      expect(flashcardReviewService.reviews, [
        ('sp1', ReviewGrade.easy),
        ('sp2', ReviewGrade.easy),
      ]);
      expect(find.byKey(const ValueKey('flashcard_2')), findsOneWidget);
    },
  );

  testWidgets('shows the multiple-choice tutorial targeting the option picker, '
      'independently of whether the flip-mode tutorial was already seen', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'has_seen_flashcard_tutorial': true,
      'has_seen_flashcard_tutorial_multiple_choice': false,
    });
    final prefs = await SharedPreferences.getInstance();
    final mcqUserPreferencesService = UserPreferencesService(prefs);

    final deckSpecies = [
      _species('sp1', 'Genus1', 'one'),
      _species('sp2', 'Genus2', 'two'),
      _species('sp3', 'Genus3', 'three'),
      _species('sp4', 'Genus4', 'four'),
    ];
    when(
      decksService.getSpeciesByDeckId('deck-1'),
    ).thenAnswer((_) async => deckSpecies);

    final flashcardService = TestFlashcardService(
      deckConfig: DeckConfig(
        deckId: 'deck-1',
        reviewMode: ReviewMode.multipleChoice,
      ),
    );
    final flashcardReviewService = TestFlashcardReviewService(
      flashcards: [_flashcard('sp1', 'Genus1', 'one')],
    );

    await tester.pumpWidget(
      _buildApp(
        DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
        flashcardService: flashcardService,
        flashcardReviewService: flashcardReviewService,
        decksService: decksService,
        enrichmentQueueService: TestINatEnrichmentQueueService(),
        watchlistService: watchlistService,
        userPreferencesService: mcqUserPreferencesService,
      ),
    );
    await tester.pumpAndSettle();
    // _maybeShowFlashcardTutorial waits 400ms before showing the coach
    // marks (see deck_page.dart); pumpAndSettle can't be used afterwards
    // since TutorialCoachMark's overlay never stops animating. Only the
    // first ("intro") step is checked — reaching the option-picker step
    // would require driving the coach mark's own tap-to-advance overlay,
    // which has no test precedent elsewhere in this codebase.
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(
      find.text(
        'Before you start: a quick look at how answering works and a '
        'couple of useful features.',
      ),
      findsOneWidget,
    );
    expect(
      mcqUserPreferencesService.hasSeenFlashcardTutorialMultipleChoice,
      isTrue,
    );
    expect(mcqUserPreferencesService.hasSeenFlashcardTutorial, isTrue);
  });

  testWidgets(
    'does not reschedule notifications if no card was reviewed this session',
    (tester) async {
      when(
        decksService.getSpeciesByDeckId('deck-1'),
      ).thenAnswer((_) async => [_species('sp1', 'Genus1', 'one')]);

      final flashcardService = TestFlashcardService(
        deckConfig: DeckConfig(deckId: 'deck-1', reviewMode: ReviewMode.flip),
      );
      final flashcardReviewService = TestFlashcardReviewService(
        flashcards: [_flashcard('sp1', 'Genus1', 'one')],
      );

      await tester.pumpWidget(
        _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          flashcardService: flashcardService,
          flashcardReviewService: flashcardReviewService,
          decksService: decksService,
          enrichmentQueueService: TestINatEnrichmentQueueService(),
          watchlistService: watchlistService,
          userPreferencesService: userPreferencesService,
        ),
      );
      await tester.pumpAndSettle();

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();

      expect(flashcardService.rescheduleNotificationsCallCount, 0);
    },
  );
}
