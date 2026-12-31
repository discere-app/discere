import 'package:discere/catalog/model/species_with_local_images.dart';
import 'package:discere/enrichment/media/service/species_media_service.dart';
import 'package:discere/learning/flashcard/repository/species_photo_gap_ack_repository.dart';
import 'package:discere/learning/flashcard/service/fsrs_service.dart';
import 'package:discere/learning/model/deck_config.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/flashcard_stat.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/name_type.dart';
import 'package:discere/learning/repository/flashcard_stat_mode_repository.dart';
import 'package:discere/learning/repository/flashcard_stat_repository.dart';
import 'package:discere/learning/service/answerable_cards_service.dart';
import 'package:discere/shared/persistence/closed_database_tolerance.dart';
import 'package:discere/shared/persistence/user_data_writes.dart';
import 'package:discere/shared/util/logger.dart';

/// The live flashcard review engine for a [DeckPage] session: sourcing due
/// cards, FSRS grading, on-demand image resolution, and photo-gap tracking.
/// Split out of `FlashcardService`, which keeps only the deck
/// config/stat/notification surface shared with `decks/` and `app/` — every
/// method here is exercised exclusively from within `flashcard/`.
///
/// The deck's configuration and the learning mode of each of its species
/// ([DeckLearningModes]) are parameters, not something this service looks
/// up. One session reads them once and hands the same values to every call,
/// so the learning mode a card was sourced for, the one its stats were
/// written under and the retention its intervals were computed with cannot
/// disagree. Which mode a card is in is always asked of the modes, never of
/// `DeckConfig.learningMode`, the deck's default.
class FlashcardReviewService {
  static final _log = Logger.forType(FlashcardReviewService);

  final FlashcardStatRepository _flashcardStatRepository;
  final FlashcardStatModeRepository _modeStats;
  final AnswerableCardsService _answerableCards;
  final SpeciesMediaService _speciesMediaService;
  final SpeciesPhotoGapAckRepository _photoGapAckRepository;

  const FlashcardReviewService(
    this._flashcardStatRepository,
    this._speciesMediaService,
    this._photoGapAckRepository, {
    required FlashcardStatModeRepository modeStats,
    required AnswerableCardsService answerableCards,
    required UserDataWrites userDataWrites,
  }) : _modeStats = modeStats,
       _answerableCards = answerableCards,
       _writes = userDataWrites;

  /// Counts a review — read the card's state, write the next one — as one
  /// write sequence for the in-app restart.
  final UserDataWrites _writes;

  /// The algorithm [config] describes. Built per call rather than injected:
  /// it is a handful of numbers off the config, and deriving it here is what
  /// keeps a changed retention from needing anything rewired.
  FsrsService _algorithmFor(DeckConfig config) => FsrsService(
    requestRetention: config.desiredRetention,
    maximumIntervalDays: config.maximumIntervalDays.toDouble(),
    learningSteps: config.learningSteps,
    relearningSteps: config.relearningSteps,
  );

  /// The due cards of every mode a species of the deck is asked in: a row
  /// counts only for the mode [modes] asks its species in, since a species
  /// keeps the rows of every mode it was ever asked in, and those may be due
  /// too — a coral asked by genus is not due because its family row is.
  Future<List<SpeciesWithLocalImages>> getFlashCardsForReview(
    String deckId,
    DeckConfig config,
    DeckLearningModes modes,
  ) async {
    final currentDate = DateTime.now();
    final withoutCard = await _prepareCards(deckId, config, modes);
    // A row of such a species may still carry a review date from before it
    // stopped being a card; it stays as it is, and is not handed out.
    final speciesIds = <String>{
      for (final mode in modes.usedModes)
        for (final stat
            in await _flashcardStatRepository.getFlashcardStatsForReview(
              deckId,
              currentDate,
              mode,
              config.nameType,
            ))
          if (modes.modeOf(stat.speciesId) == mode &&
              !withoutCard.contains(stat.speciesId))
            stat.speciesId,
    };

    if (speciesIds.isEmpty) {
      return [];
    }

    final flashCards = await getFlashCardsForSpecies(speciesIds);
    flashCards.shuffle();
    return flashCards;
  }

  /// Resolves [species] into cards in one bundled pass — the whole set costs
  /// a fixed number of queries, so a session's load time does not grow with
  /// the number of due cards.
  Future<List<SpeciesWithLocalImages>> getFlashCardsForSpecies(
    Set<String> species,
  ) {
    return _speciesMediaService.resolveAllFromCache(species);
  }

  /// Species in [speciesIds] that still have no local picture at all and
  /// haven't already been acknowledged (via [acknowledgePhotoGaps]) for
  /// [deckId] — i.e. species the "no photo found" gaps dialog should still
  /// ask about. Relying on what is on disk here is safe precisely because
  /// callers only invoke this once a deck's image-enrichment stages are
  /// complete (see [DeckSessionPresenter.filterReviewableCards]'s doc for the
  /// same invariant): at that point a missing picture file means both the
  /// reference image and the iNaturalist lookup were tried and came up empty,
  /// not just "not downloaded yet".
  ///
  /// Two phases, because the two questions cost very different amounts. Which
  /// species have a gap is decided from the candidate image URLs alone
  /// ([SpeciesMediaService.findSpeciesWithoutLocalImage]); only the gaps are
  /// then loaded as full cards, because that is what the dialog needs them for
  /// — a display name, and therefore common names and classification. Resolving
  /// the whole deck that way would pay the full taxonomy load for every species
  /// just to throw all but a handful away.
  ///
  /// The acknowledged species are subtracted first rather than filtered out
  /// afterwards: this runs alongside the first card of a session and shares its
  /// database connection, so species the dialog can no longer ask about are not
  /// worth examining.
  Future<List<SpeciesWithLocalImages>> getUnacknowledgedPhotoGaps(
    String deckId,
    Set<String> speciesIds,
  ) async {
    final acknowledged = await _photoGapAckRepository
        .getAcknowledgedSpeciesIds(deckId);
    final candidates = speciesIds.difference(acknowledged);
    if (candidates.isEmpty) return const [];

    final gaps = await _speciesMediaService.findSpeciesWithoutLocalImage(
      candidates,
    );
    if (gaps.isEmpty) return const [];
    return getFlashCardsForSpecies(gaps);
  }

  Future<void> acknowledgePhotoGaps(String deckId, Set<String> speciesIds) =>
      _photoGapAckRepository.acknowledge(deckId, speciesIds);

  Future<SpeciesWithLocalImages?> ensureSingleImageForSpecies(
    String speciesId,
  ) {
    return _speciesMediaService.resolveEnsuringSingleImage(speciesId);
  }

  /// Initializes up to [batchSize] cards, across every mode the deck's
  /// species are asked in ([DeckLearningModes.usedModes]): one card of each
  /// mode in turn, for as long as that mode has uninitialized cards left, so
  /// no mode waits for another — the corals of a reef deck come in among its
  /// fish from the first batch on, rather than once every fish is in. A mode
  /// that runs out leaves the rest of the batch to the others. The
  /// uninitialized rows of a mode come in no particular order, so there is no
  /// order within a mode to keep.
  Future<void> initializeNextBatch(
    String deckId,
    DeckConfig config,
    DeckLearningModes modes, {
    int batchSize = 10,
  }) async {
    // A review session starts this without awaiting it.
    await runToleratingClosedDatabase(
      _log,
      () => _writes.run(() async {
        final withoutCard = await _prepareCards(deckId, config, modes);
        final deckSpecies = await _flashcardStatRepository
            .getSpeciesIdsByDeckId(deckId);
        final candidatesByMode = [
          for (final mode in modes.usedModes)
            // A species asked in another mode is no card of this one,
            // however uninitialized its row here.
            (await _modeStats.getUninitializedStats(
              deckId,
              mode,
              config.nameType,
              limit: batchSize,
              excludedSpeciesIds: {
                ...withoutCard,
                for (final speciesId in deckSpecies)
                  if (modes.modeOf(speciesId) != mode) speciesId,
              },
            )).toList(),
        ];
        final uninitializedStats = <FlashcardStat>[];
        for (var turn = 0; uninitializedStats.length < batchSize; turn++) {
          final round = [
            for (final candidates in candidatesByMode)
              if (turn < candidates.length) candidates[turn],
          ];
          if (round.isEmpty) break;
          uninitializedStats.addAll(
            round.take(batchSize - uninitializedStats.length),
          );
        }

        final now = DateTime.now();
        await _flashcardStatRepository.insertOrUpdateFlashcardStats({
          for (final stat in uninitializedStats)
            stat.copyWith(nextReviewDate: now),
        });
      }),
    );
  }

  /// Seeds a row of each of [modes]' modes for every species of the deck,
  /// and returns the species that are no card in the mode they are asked in
  /// (see [AnswerableCardsService]).
  Future<Set<String>> _prepareCards(
    String deckId,
    DeckConfig config,
    DeckLearningModes modes,
  ) async {
    for (final mode in modes.usedModes) {
      await _flashcardStatRepository.ensureStatsForLearningMode(
        deckId,
        mode,
        config.nameType,
      );
    }
    return _answerableCards.speciesWithoutCard(deckId, modes);
  }

  /// Grades a single card. Does not touch notification scheduling — callers
  /// reviewing multiple cards in a row (e.g. a review session) should call
  /// `FlashcardService.rescheduleNotifications` once after the session ends,
  /// not per card.
  ///
  /// Graded in the mode [modes] asks the species in: the answer the user
  /// gave was to that question, and only that mode's progress learns from
  /// it.
  Future<FlashcardStat> reviewCard(
    String speciesId,
    String deckId,
    DeckConfig config,
    DeckLearningModes modes,
    ReviewGrade grade,
  ) => _writes.run(() async {
    FlashcardStat flashcardStat = await _getFlashcardStat(
      speciesId,
      deckId,
      modes.modeOf(speciesId),
      config.nameType,
    );
    final algorithm = _algorithmFor(config);

    flashcardStat = algorithm.reviewCard(flashcardStat, grade);

    await _saveFlashcardStat(flashcardStat);

    return flashcardStat;
  });

  /// Returns user-friendly interval strings for each grade, from the
  /// progress [reviewCard] would grade.
  Future<Map<ReviewGrade, String>> getPreviewIntervals(
    String speciesId,
    String deckId,
    DeckConfig config,
    DeckLearningModes modes,
  ) async {
    final stat = await _getFlashcardStat(
      speciesId,
      deckId,
      modes.modeOf(speciesId),
      config.nameType,
    );
    return _algorithmFor(config).previewIntervals(stat);
  }

  Future<FlashcardStat> _getFlashcardStat(
    String speciesId,
    String deckId,
    LearningMode learningMode,
    NameType nameType,
  ) async {
    return await _flashcardStatRepository.getFlashcardStat(
          speciesId,
          deckId,
          learningMode,
          nameType,
        ) ??
        FlashcardStat(
          speciesId: speciesId,
          deckId: deckId,
          learningMode: learningMode,
          nameType: nameType,
        );
  }

  Future<void> _saveFlashcardStat(FlashcardStat flashcardStat) {
    return _flashcardStatRepository.insertOrUpdateFlashcardStats({
      flashcardStat,
    });
  }
}
