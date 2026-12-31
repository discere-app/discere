import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/learning_mode.dart';

/// Whether the front of a card says which rank it asks for, and which.
///
/// A deck asking every species for the species needs no such note: the
/// photo is the question and the species the answer, as on any flashcard.
/// Any other question does — a card asking for the family looks just like
/// one asking for the species — and so does every card of a deck whose
/// species are asked different things, a species card included, since the
/// user can no longer tell from the deck what the next card wants.
class AskedRankPresenter {
  const AskedRankPresenter();

  /// The learning mode whose rank the front of [speciesId]'s card names,
  /// `null` for a card that names none.
  LearningMode? askedRankOf(DeckLearningModes modes, String speciesId) {
    final mode = modes.modeOf(speciesId);
    return mode == LearningMode.species && modes.isUniform ? null : mode;
  }
}
