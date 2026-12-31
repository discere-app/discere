import 'package:discere/learning/flashcard/asked_rank_presenter.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/subdeck.dart';
import 'package:flutter_test/flutter_test.dart';

/// A deck in [deckMode] whose `corals` subdeck asks `coral` by genus.
DeckLearningModes _mixed(LearningMode deckMode) => DeckLearningModes.of(
  deckMode,
  subdecks: const [
    Subdeck(
      deckId: 'reef',
      id: 'corals',
      name: 'Corals',
      sortOrder: 0,
      isActive: true,
      learningMode: LearningMode.genus,
    ),
  ],
  subdeckIdBySpeciesId: const {'coral': 'corals'},
);

void main() {
  const presenter = AskedRankPresenter();

  test('a deck asking every species for the species names no rank', () {
    expect(
      presenter.askedRankOf(
        const DeckLearningModes.uniform(LearningMode.species),
        'fish',
      ),
      isNull,
    );
  });

  test('a deck asking every species for its family names the family', () {
    expect(
      presenter.askedRankOf(
        const DeckLearningModes.uniform(LearningMode.family),
        'fish',
      ),
      LearningMode.family,
    );
  });

  test('a mixed deck names every card\'s rank, the species included', () {
    final modes = _mixed(LearningMode.species);

    expect(presenter.askedRankOf(modes, 'fish'), LearningMode.species);
    expect(presenter.askedRankOf(modes, 'coral'), LearningMode.genus);
  });
}
