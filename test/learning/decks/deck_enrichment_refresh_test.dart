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
import 'package:discere/learning/flashcard/service/deck_session_service.dart';
import 'package:discere/learning/flashcard/service/flashcard_review_service.dart';
import 'package:discere/learning/flashcard/service/fsrs_service.dart';
import 'package:discere/learning/flashcard/service/multiple_choice_distractor_pool_service.dart';
import 'package:discere/learning/model/base_deck.dart';
import 'package:discere/learning/model/deck_config.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/deck_stat.dart';
import 'package:discere/learning/model/flashcard_stat.dart';
import 'package:discere/learning/service/decks_service.dart';
import 'package:discere/learning/service/flashcard_service.dart';
import 'package:discere/shared/l10n/app_localizations_delegates.dart';
import 'package:discere/shared/persistence/user_data_writes.dart';
import 'package:discere/shared/service/host_cooldown_tracker.dart';
import 'package:discere/shared/service/notification_service.dart';
import 'package:discere/shared/service/user_preferences_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../mocks.mocks.dart';
import '../../support/answerable_cards_in_deck_mode.dart';

class TestFlashcardService implements FlashcardService {
  @override
  Future<DeckStat> getDeckStat(String deckId) async => DeckStat(1, 1, 0);

  @override
  Future<DeckConfig> getDeckConfig(String deckId) async =>
      DeckConfig(deckId: deckId);

  @override
  Future<void> saveDeckConfig(DeckConfig config) async {}

  @override
  Future<void> rescheduleNotifications({
    String? notificationTitle,
    String Function(int count)? notificationBodyBuilder,
  }) async {}
}

class TestFlashcardReviewService implements FlashcardReviewService {
  int getFlashCardsCallCount = 0;
  int ensureSingleImageCallCount = 0;

  @override
  Future<List<SpeciesWithLocalImages>> getFlashCardsForReview(
    String deckId,
    DeckConfig config,
    DeckLearningModes learningModes,
  ) async {
    getFlashCardsCallCount++;
    return [_speciesWithImages('sp1')];
  }

  @override
  Future<Map<ReviewGrade, String>> getPreviewIntervals(
    String speciesId,
    String deckId,
    DeckConfig config,
    DeckLearningModes learningModes,
  ) async => const {};

  @override
  Future<void> initializeNextBatch(
    String deckId,
    DeckConfig config,
    DeckLearningModes learningModes, {
    int batchSize = 10,
  }) async {}

  @override
  Future<FlashcardStat> reviewCard(
    String speciesId,
    String deckId,
    DeckConfig config,
    DeckLearningModes learningModes,
    ReviewGrade grade,
  ) async => FlashcardStat(speciesId: speciesId, deckId: deckId);

  @override
  Future<List<SpeciesWithLocalImages>> getFlashCardsForSpecies(
    Set<String> species,
  ) async => [_speciesWithImages('sp1')];

  @override
  Future<SpeciesWithLocalImages?> ensureSingleImageForSpecies(
    String speciesId,
  ) async {
    ensureSingleImageCallCount++;
    return _speciesWithOneLocalImage(speciesId);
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

class TestINatEnrichmentQueueService extends ChangeNotifier
    implements INatEnrichmentQueueService {
  final Map<String, DeckEnrichmentInfo> _deckInfoById = {};
  int enterInteractivePriorityModeCallCount = 0;
  int leaveInteractivePriorityModeCallCount = 0;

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
  DeckEnrichmentInfo deckInfo(String deckId) {
    return _deckInfoById[deckId] ??
        const DeckEnrichmentInfo(
          status: EnrichmentJobStatus.completed,
          state: DeckEnrichmentState.done,
          lastCompletedAt: null,
          lastAttemptedAt: null,
        );
  }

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
  Future<void> enterInteractivePriorityMode() async {
    enterInteractivePriorityModeCallCount++;
  }

  @override
  Future<void> leaveInteractivePriorityMode() async {
    leaveInteractivePriorityModeCallCount++;
  }

  void updateDeck(
    String deckId, {
    required EnrichmentJobStatus status,
    required DateTime? lastCompletedAt,
    DateTime? lastAttemptedAt,
  }) {
    _deckInfoById[deckId] = DeckEnrichmentInfo(
      status: status,
      state: DeckEnrichmentState.done,
      lastCompletedAt: lastCompletedAt,
      lastAttemptedAt: lastAttemptedAt,
    );
    notifyListeners();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('DeckPage reloads flashcards when deck enrichment completes', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'has_seen_flashcard_tutorial': true,
    });
    final prefs = await SharedPreferences.getInstance();
    final watchlistService = WatchlistService(prefs);
    final userPreferencesService = UserPreferencesService(prefs);
    final flashcardService = TestFlashcardService();
    final flashcardReviewService = TestFlashcardReviewService();
    final enrichmentQueueService = TestINatEnrichmentQueueService();
    final decksService = MockDecksService();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<FlashcardService>.value(value: flashcardService),
          ChangeNotifierProvider<DecksService>.value(value: decksService),
          ChangeNotifierProvider<INatEnrichmentQueueService>.value(
            value: enrichmentQueueService,
          ),
          ChangeNotifierProvider<WatchlistService>.value(
            value: watchlistService,
          ),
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
        child: _buildApp(
          DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(flashcardReviewService.getFlashCardsCallCount, 1);

    enrichmentQueueService.updateDeck(
      'deck-1',
      status: EnrichmentJobStatus.runningForeground,
      lastCompletedAt: null,
      lastAttemptedAt: null,
    );
    await tester.pump();
    expect(flashcardReviewService.getFlashCardsCallCount, 1);

    enrichmentQueueService.updateDeck(
      'deck-1',
      status: EnrichmentJobStatus.completed,
      lastCompletedAt: DateTime(2026, 4, 12, 12),
      lastAttemptedAt: DateTime(2026, 4, 12, 12),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(flashcardReviewService.getFlashCardsCallCount, 2);
  });

  testWidgets(
    'DeckPage prioritizes a single image download for the current flashcard',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'has_seen_flashcard_tutorial': true,
      });
      final prefs = await SharedPreferences.getInstance();
      final watchlistService = WatchlistService(prefs);
      final userPreferencesService = UserPreferencesService(prefs);
      final flashcardService = TestFlashcardService();
      final flashcardReviewService = TestFlashcardReviewService();
      final enrichmentQueueService = TestINatEnrichmentQueueService();
      final decksService = MockDecksService();

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            Provider<FlashcardService>.value(value: flashcardService),
            ChangeNotifierProvider<DecksService>.value(value: decksService),
            ChangeNotifierProvider<INatEnrichmentQueueService>.value(
              value: enrichmentQueueService,
            ),
            ChangeNotifierProvider<WatchlistService>.value(
              value: watchlistService,
            ),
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
          child: _buildApp(
            DeckPage(deck: BaseDeck(id: 'deck-1', name: 'Test Deck', description: 'Description')),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(enrichmentQueueService.enterInteractivePriorityModeCallCount, 1);
      expect(flashcardReviewService.getFlashCardsCallCount, 1);
      expect(flashcardReviewService.ensureSingleImageCallCount, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();

      expect(enrichmentQueueService.leaveInteractivePriorityModeCallCount, 1);
    },
  );
}

SpeciesWithLocalImages _speciesWithImages(String id) {
  return SpeciesWithLocalImages(
    Species(
      id,
      id,
      'fishbase',
      'species',
      const {},
      Classification(
        'Genus',
        const {},
        null,
        'Family',
        const {},
        'Order',
        const {},
        'Class',
        const {},
        null,
      ),
      const [],
    ),
    const [],
  );
}

SpeciesWithLocalImages _speciesWithOneLocalImage(String id) {
  return SpeciesWithLocalImages(_speciesWithImages(id).species, [
    LocalPicture(
      Picture(id: 'pic1', species: 'sp1', origin: 'inaturalist', isUsable: 1),
      '/tmp/image.jpg',
    ),
  ]);
}

Widget _buildApp(Widget home) {
  return MaterialApp(
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  );
}
