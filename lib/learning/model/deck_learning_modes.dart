import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/subdeck.dart';

/// The learning mode each species of a deck is asked in: the deck's own
/// (`DeckConfig.learningMode`), unless the species lies in a switched-on
/// subdeck that sets another one (`Subdeck.learningMode`).
///
/// The one answer to that question. Sourcing, counting and grading a card,
/// its answer options and what the card says it asks for all read it from
/// here, so a species cannot be sourced in one mode and graded in another.
/// A species lies in at most one subdeck, so its mode is never ambiguous.
///
/// A switched-off subdeck sets nothing: its species are no card at all
/// (`AnswerableCardsService`), and a mode for them would only make the deck
/// look mixed. A subdeck whose mode is the deck's own does not deviate
/// either.
class DeckLearningModes {
  /// What a species outside any deviating subdeck is asked in.
  final LearningMode deckMode;

  /// The species asked in another mode than [deckMode], with that mode.
  final Map<String, LearningMode> _deviatingModeBySpeciesId;

  /// A deck whose every species is asked in [deckMode].
  const DeckLearningModes.uniform(this.deckMode)
    : _deviatingModeBySpeciesId = const {};

  /// The modes of a deck in [deckMode] whose [subdecks] hold its species as
  /// [subdeckIdBySpeciesId] says.
  factory DeckLearningModes.of(
    LearningMode deckMode, {
    required List<Subdeck> subdecks,
    required Map<String, String> subdeckIdBySpeciesId,
  }) {
    final deviatingModeBySubdeckId = {
      for (final subdeck in subdecks)
        if (subdeck.isActive &&
            subdeck.learningMode != null &&
            subdeck.learningMode != deckMode)
          subdeck.id: subdeck.learningMode!,
    };
    return DeckLearningModes._(deckMode, {
      for (final MapEntry(key: speciesId, value: subdeckId)
          in subdeckIdBySpeciesId.entries)
        speciesId: ?deviatingModeBySubdeckId[subdeckId],
    });
  }

  const DeckLearningModes._(this.deckMode, this._deviatingModeBySpeciesId);

  /// What [speciesId] is asked in.
  LearningMode modeOf(String speciesId) =>
      _deviatingModeBySpeciesId[speciesId] ?? deckMode;

  /// Whether every species is asked in [deckMode].
  bool get isUniform => _deviatingModeBySpeciesId.isEmpty;

  /// Every mode a species of the deck may be asked in: [deckMode] first,
  /// then those the subdecks set, in the order of [LearningMode.values].
  /// [deckMode] is in it even when every species deviates from it — a
  /// species added later starts in no subdeck, and so in [deckMode].
  List<LearningMode> get usedModes => [
    deckMode,
    for (final mode in LearningMode.values)
      if (mode != deckMode && _deviatingModeBySpeciesId.containsValue(mode))
        mode,
  ];

  /// Whether some species is asked for a rank rather than the species
  /// itself ([LearningMode.askedRank]) — false only for a deck asking every
  /// species for the species, which no subdeck then deviates from.
  bool get asksForRank => usedModes.any((mode) => mode.askedRank != null);

  /// Those of [speciesIds] asked in [mode].
  Set<String> speciesIn(LearningMode mode, Iterable<String> speciesIds) => {
    for (final speciesId in speciesIds)
      if (modeOf(speciesId) == mode) speciesId,
  };
}
