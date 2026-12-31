import 'package:discere/learning/model/learning_mode.dart';

/// A subdeck of a stored deck, as the edit page shows it.
class Subdeck {
  final String deckId;

  /// The id the deck's JSON gave it (`CreateSubdeck.id`), or a generated one
  /// for a subdeck the user added.
  final String id;
  final String name;
  final int sortOrder;

  /// Whether its species are cards. A switched-off subdeck keeps its
  /// species and their progress; they are only left out when read.
  final bool isActive;

  /// What its species are asked for, `null` for the deck's own learning mode
  /// (`DeckConfig.learningMode`). Which mode each species of a deck ends up
  /// in is `DeckLearningModes`' answer.
  final LearningMode? learningMode;

  const Subdeck({
    required this.deckId,
    required this.id,
    required this.name,
    required this.sortOrder,
    required this.isActive,
    this.learningMode,
  });

  /// A `deck_subdecks` row.
  factory Subdeck.fromMap(Map<String, dynamic> map) => Subdeck(
    deckId: map['deck_id'] as String,
    id: map['subdeck_id'] as String,
    name: map['name'] as String,
    sortOrder: map['sort_order'] as int,
    isActive: map['is_active'] == 1,
    learningMode: switch (map['learning_mode']) {
      final String mode => LearningMode.fromStorage(mode),
      _ => null,
    },
  );
}
