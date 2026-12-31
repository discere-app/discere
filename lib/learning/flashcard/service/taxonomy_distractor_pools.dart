import 'package:discere/catalog/model/species.dart';
import 'package:discere/learning/flashcard/answer_options_presenter.dart';
import 'package:discere/learning/flashcard/service/multiple_choice_distractor_pool_service.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/name_type.dart';
import 'package:discere/shared/model/language.dart';

/// The distractor name pools of one multiple-choice review session, built on
/// first use and kept per learning mode and taxonomic scope.
///
/// A card's options are names of the rank its species is asked for
/// ([DeckLearningModes]), so each mode has pools of its own, fed only by
/// the deck species asked in that mode: a genus question about a coral in a
/// family deck draws on the deck's other corals and the coral's relatives,
/// not on the genera of the deck's fish, which nobody is asked to tell apart
/// from it.
///
/// Cards sharing a mode and scope — the rank above the one being tested, see
/// [_scopeIdFor] — share a pool, so the pool is the right unit to cache, but
/// building every scope's pool up front makes
/// opening a deck pay for cards the user may never reach, since
/// [MultipleChoiceDistractorPoolService.buildPool] queries the reference
/// database whenever the deck itself holds too few close relatives. Built
/// per scope on demand, a card costs only its own scope, and each scope is
/// paid for once per session.
///
/// A pool is built for whichever card of its scope asks first, yet has to
/// serve all of them. It does, because it is the scope's pool rather than
/// that card's: it holds the scope's own deck species too, and — as far as
/// the deck has them — enough distinct names that every card keeps its
/// distractors after dropping its own (see
/// [AnswerOptionsPresenter.minimumPoolSize]).
///
/// Session-scoped by construction: it holds the deck's species and the
/// configuration the pools were derived from, so a changed deck or
/// configuration means a new instance rather than an invalidated cache.
class TaxonomyDistractorPools {
  final MultipleChoiceDistractorPoolService _poolService;
  final AnswerOptionsPresenter _answerOptionsPresenter;
  final List<Species> _deckSpecies;
  final DeckLearningModes _learningModes;
  final NameType _nameType;
  final Language _language;

  final Map<(LearningMode, String), Future<List<String>>> _poolByScope = {};
  final Map<LearningMode, List<Species>> _deckSpeciesByMode = {};
  final Map<LearningMode, List<String>> _deckWidePoolByMode = {};

  TaxonomyDistractorPools({
    required MultipleChoiceDistractorPoolService poolService,
    required List<Species> deckSpecies,
    required DeckLearningModes learningModes,
    required NameType nameType,
    required Language language,
    AnswerOptionsPresenter answerOptionsPresenter =
        const AnswerOptionsPresenter(),
  }) : _poolService = poolService,
       _deckSpecies = deckSpecies,
       _learningModes = learningModes,
       _nameType = nameType,
       _language = language,
       _answerOptionsPresenter = answerOptionsPresenter;

  /// The names [species]'s distractors are drawn from.
  Future<List<String>> poolFor(Species species) {
    final mode = _learningModes.modeOf(species.id);
    final scopeId = _scopeIdFor(species, mode);
    if (scopeId == null) return Future.value(_deckWideNames(mode));
    return _poolByScope.putIfAbsent(
      (mode, scopeId),
      () => _poolService.buildPool(
        currentSpecies: species,
        deckSpecies: _deckSpeciesIn(mode),
        learningMode: mode,
        language: _language,
        nameType: _nameType,
      ),
    );
  }

  /// These pools for the deck without [speciesId], starting over: a pool
  /// built before may hold the removed species' name from the deck, which
  /// would keep offering it as a distractor after it left the deck.
  TaxonomyDistractorPools withoutSpecies(String speciesId) =>
      TaxonomyDistractorPools(
        poolService: _poolService,
        deckSpecies: _deckSpecies
            .where((species) => species.id != speciesId)
            .toList(),
        learningModes: _learningModes,
        nameType: _nameType,
        language: _language,
        answerOptionsPresenter: _answerOptionsPresenter,
      );

  /// The ancestor id whose pool [species], asked in [mode], draws from: its
  /// genus in species mode, its family in genus mode, its order in family
  /// mode. `null` when the species is missing that classification id (e.g. an
  /// imported species without full reference-DB linkage) — such a card falls
  /// back to the pool of the whole deck's species in its mode.
  String? _scopeIdFor(Species species, LearningMode mode) => switch (mode) {
    LearningMode.species => species.classification.genusId,
    LearningMode.genus => species.classification.familyId,
    LearningMode.family => species.classification.orderId,
  };

  /// The distinct primary names of the deck's species asked in [mode] — the
  /// fallback for a species that carries no scope id. Computed on first use
  /// for the same reason the scoped pools are: a session where every card has
  /// a scope never needs it.
  List<String> _deckWideNames(LearningMode mode) =>
      _deckWidePoolByMode[mode] ??= _answerOptionsPresenter
          .distinctPrimaryNames(
            _deckSpeciesIn(mode),
            _language,
            mode,
            _nameType,
          );

  /// The deck's species asked in [mode].
  List<Species> _deckSpeciesIn(LearningMode mode) =>
      _deckSpeciesByMode[mode] ??= [
        for (final species in _deckSpecies)
          if (_learningModes.modeOf(species.id) == mode) species,
      ];
}
