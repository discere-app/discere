import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/subdeck.dart';
import 'package:flutter_test/flutter_test.dart';

Subdeck _subdeck(String id, {LearningMode? mode, bool isActive = true}) =>
    Subdeck(
      deckId: 'reef',
      id: id,
      name: id,
      sortOrder: 0,
      isActive: isActive,
      learningMode: mode,
    );

/// A family deck of a fish in no subdeck, a fish in `level-1` and a coral in
/// `corals`, which [corals] describes.
DeckLearningModes _reef(Subdeck corals) => DeckLearningModes.of(
  LearningMode.family,
  subdecks: [_subdeck('level-1'), corals],
  subdeckIdBySpeciesId: const {'fish-1': 'level-1', 'coral': 'corals'},
);

void main() {
  group('DeckLearningModes.of', () {
    test('asks a species of a subdeck in another mode in that mode, every '
        'other species in the deck\'s', () {
      final modes = _reef(_subdeck('corals', mode: LearningMode.genus));

      expect(modes.modeOf('coral'), LearningMode.genus);
      expect(modes.modeOf('fish-1'), LearningMode.family);
      expect(modes.modeOf('fish-outside'), LearningMode.family);
      expect(modes.isUniform, isFalse);
      expect(modes.usedModes, [LearningMode.family, LearningMode.genus]);
    });

    test('a switched-off subdeck sets nothing', () {
      final modes = _reef(
        _subdeck('corals', mode: LearningMode.genus, isActive: false),
      );

      expect(modes.modeOf('coral'), LearningMode.family);
      expect(modes.isUniform, isTrue);
      expect(modes.usedModes, [LearningMode.family]);
    });

    test('a subdeck in the deck\'s own mode does not deviate', () {
      final modes = _reef(_subdeck('corals', mode: LearningMode.family));

      expect(modes.isUniform, isTrue);
      expect(modes.usedModes, [LearningMode.family]);
    });
  });

  group('asksForRank', () {
    test('only a deck asking every species for the species asks for none', () {
      expect(
        const DeckLearningModes.uniform(LearningMode.species).asksForRank,
        isFalse,
      );
      expect(
        const DeckLearningModes.uniform(LearningMode.genus).asksForRank,
        isTrue,
      );
      expect(
        DeckLearningModes.of(
          LearningMode.species,
          subdecks: [_subdeck('corals', mode: LearningMode.genus)],
          subdeckIdBySpeciesId: const {'coral': 'corals'},
        ).asksForRank,
        isTrue,
      );
    });
  });

  test('speciesIn picks the species asked in a mode', () {
    final modes = _reef(_subdeck('corals', mode: LearningMode.genus));

    expect(modes.speciesIn(LearningMode.genus, ['fish-1', 'coral']), {'coral'});
    expect(modes.speciesIn(LearningMode.family, ['fish-1', 'coral']), {
      'fish-1',
    });
  });
}
