import 'package:discere/learning/model/deck_config.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:mockito/mockito.dart';

import '../mocks.mocks.dart';

/// A mocked `AnswerableCardsService` whose decks ask every species in the
/// deck's own learning mode — what a review session of a deck without
/// subdeck modes reads. Anything else a test asks of it stays unstubbed.
MockAnswerableCardsService answerableCardsInDeckMode() {
  final answerableCards = MockAnswerableCardsService();
  when(answerableCards.learningModesOf(any)).thenAnswer(
    (invocation) async => DeckLearningModes.uniform(
      (invocation.positionalArguments.single as DeckConfig).learningMode,
    ),
  );
  return answerableCards;
}
