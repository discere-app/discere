import 'package:discere/learning/model/create_subdeck.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _subdeckJson({Object? learningMode}) => {
  'id': 'corals',
  'name': 'Corals',
  'speciesNames': ['Acropora cervicornis'],
  'learningMode': ?learningMode,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('CreateSubdeck learning mode', () {
    test('is read as its storage value', () {
      final subdeck = CreateSubdeck.fromJson(
        _subdeckJson(learningMode: 'genus'),
      );

      expect(subdeck.learningMode, LearningMode.genus);
    });

    test('a subdeck that sets none has none and is written without the '
        'key', () {
      final subdeck = CreateSubdeck.fromJson(_subdeckJson());

      expect(subdeck.learningMode, isNull);
      expect(subdeck.toJson().keys, isNot(contains('learningMode')));
    });

    test('an unknown value or one of the wrong type reads as none, the rest '
        'of the subdeck as usual', () {
      for (final value in ['order', 3]) {
        final subdeck = CreateSubdeck.fromJson(
          _subdeckJson(learningMode: value),
        );

        expect(subdeck.learningMode, isNull, reason: '$value');
        expect(subdeck.speciesNames, {'Acropora cervicornis'});
      }
    });

    test('a subdeck read back from its JSON has the same mode', () {
      const original = CreateSubdeck(
        id: 'corals',
        name: 'Corals',
        speciesNames: {'Acropora cervicornis'},
        learningMode: LearningMode.genus,
      );

      final json = original.toJson();

      expect(json['learningMode'], 'genus');
      expect(CreateSubdeck.fromJson(json).learningMode, LearningMode.genus);
    });

    test('is kept when the species are replaced', () {
      const original = CreateSubdeck(
        id: 'corals',
        name: 'Corals',
        speciesNames: {'Acropora cervicornis'},
        learningMode: LearningMode.genus,
      );

      final copy = original.withSpeciesNames({'Porites porites'});

      expect(copy.speciesNames, {'Porites porites'});
      expect(copy.learningMode, LearningMode.genus);
      expect((copy.id, copy.name), ('corals', 'Corals'));
    });
  });
}
