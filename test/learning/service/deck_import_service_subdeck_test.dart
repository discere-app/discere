import 'package:discere/learning/model/create_deck.dart';
import 'package:discere/learning/model/create_subdeck.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/learning_test_stack.dart';

/// A deck with subdecks imported from its JSON and shared again, against
/// real databases.
const _deckJson = '''
{
  "name": "Sharks",
  "description": "",
  "speciesNames": ["Carcharodon carcharias", "Prionace glauca",
                   "Rhincodon typus", "Zzz unknownus"],
  "subdecks": [
    {"id": "l1", "name": "Level 1",
     "speciesNames": ["Carcharodon carcharias"]},
    {"id": "l2", "name": "Level 2",
     "speciesNames": ["Prionace glauca", "Zzz unknownus"],
     "learningMode": "genus"}
  ]
}
''';

const _greatWhite = 'discere:species:694';
const _blueShark = 'discere:species:834';
const _whaleShark = 'discere:species:1872';
const _tigerShark = 'discere:species:822';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late LearningTestStack stack;
  late String deckId;

  setUp(() async {
    stack = await LearningTestStack.open();
    final result = await stack.importService.importDecks([
      CreateDeck.fromJsonString(_deckJson),
    ]);
    deckId = result.importedDeckIds.single;
  });

  tearDown(() => stack.close());

  test('imports one deck, every subdeck active, each species in its own and '
      'the rest in none', () async {
    expect(await stack.stats.getSpeciesIdsByDeckId(deckId), {
      _greatWhite,
      _blueShark,
      _whaleShark,
    });
    final subdecks = await stack.decksService.getSubdecks(deckId);
    expect(subdecks.map((s) => (s.id, s.name, s.isActive)), [
      ('l1', 'Level 1', true),
      ('l2', 'Level 2', true),
    ]);
    expect(await stack.subdecks.getSubdeckIdBySpeciesId(deckId), {
      _greatWhite: 'l1',
      _blueShark: 'l2',
    });
  });

  test('a name resolved later lands in the subdeck it was listed in', () async {
    await stack.decksService.addResolvedSpeciesToDeck(
      deckId,
      _tigerShark,
      resolvedName: 'Zzz unknownus',
    );

    expect(
      await stack.stats.getSpeciesIdsByDeckId(deckId),
      contains(_tigerShark),
    );
    expect(
      (await stack.subdecks.getSubdeckIdBySpeciesId(deckId))[_tigerShark],
      'l2',
    );
  });

  test('a species added by hand belongs to no subdeck', () async {
    await stack.decksService.addSpeciesToDeck(deckId, {_tigerShark});

    expect(
      (await stack.subdecks.getSubdeckIdBySpeciesId(
        deckId,
      )).containsKey(_tigerShark),
      isFalse,
    );
  });

  test('a removed species leaves its subdeck', () async {
    await stack.decksService.removeSpeciesFromDeck(deckId, _blueShark);

    expect(await stack.subdecks.getSubdeckIdBySpeciesId(deckId), {
      _greatWhite: 'l1',
    });
  });

  test('a shared deck keeps its subdecks', () async {
    await stack.decksService.setActiveSubdecks(deckId, {'l1'});

    final shared = (await stack.decksService.getCreateDeck(deckId)).toJson();
    final reimported = await stack.importService.importDecks([
      CreateDeck.fromJson(shared),
    ]);
    final copyId = reimported.importedDeckIds.single;

    expect(
      (shared['subdecks'] as List).map((s) => (s as Map)['speciesNames']),
      [
        ['Carcharodon carcharias'],
        ['Prionace glauca'],
      ],
    );
    expect(await stack.subdecks.getSubdeckIdBySpeciesId(copyId), {
      _greatWhite: 'l1',
      _blueShark: 'l2',
    });
    // What was switched off is the sharer's choice, not part of the deck.
    expect(
      (await stack.decksService.getSubdecks(copyId)).map((s) => s.isActive),
      [true, true],
    );
  });

  test('a deck without subdecks is shared without the key', () async {
    final flat = await stack.importService.importDecks([
      CreateDeck(
        name: 'Flat',
        description: '',
        speciesNames: {'Rhincodon typus'},
      ),
    ]);

    final shared = (await stack.decksService.getCreateDeck(
      flat.importedDeckIds.single,
    )).toJson();

    expect(shared.containsKey('subdecks'), isFalse);
  });

  test('a deck created from a reviewed species list keeps the subdecks for '
      'the names left in it', () async {
    final created = await stack.importService.importDeckFromSpeciesNames(
      name: 'Reviewed',
      description: '',
      // Blue shark taken out, tiger shark added.
      scientificNames: ['Carcharodon carcharias', 'Galeocerdo cuvier'],
      subdecks: const [
        CreateSubdeck(
          id: 'l1',
          name: 'Level 1',
          speciesNames: {'Carcharodon carcharias'},
        ),
        CreateSubdeck(
          id: 'l2',
          name: 'Level 2',
          speciesNames: {'Prionace glauca'},
        ),
      ],
    );

    expect(await stack.stats.getSpeciesIdsByDeckId(created.deckId), {
      _greatWhite,
      _tigerShark,
    });
    expect(
      (await stack.decksService.getSubdecks(created.deckId)).map((s) => s.id),
      ['l1', 'l2'],
    );
    expect(await stack.subdecks.getSubdeckIdBySpeciesId(created.deckId), {
      _greatWhite: 'l1',
    });
  });
  group('a subdeck\'s learning mode', () {
    Future<List<LearningMode?>> modesOf(String deckId) async => [
      for (final s in await stack.decksService.getSubdecks(deckId))
        s.learningMode,
    ];

    test('is stored on import', () async {
      expect(await modesOf(deckId), [null, LearningMode.genus]);
    });

    test('is shared as stored, and a subdeck in the deck\'s mode without '
        'the key', () async {
      final shared = (await stack.decksService.getCreateDeck(deckId)).toJson();
      final reimported = await stack.importService.importDecks([
        CreateDeck.fromJson(shared),
      ]);

      final [first, second] = [
        for (final s in shared['subdecks'] as List) s as Map<String, dynamic>,
      ];
      expect(first.containsKey('learningMode'), isFalse);
      expect(second['learningMode'], 'genus');
      expect(await modesOf(reimported.importedDeckIds.single), [
        null,
        LearningMode.genus,
      ]);
    });

    test('is kept by a deck created from a reviewed species list', () async {
      final created = await stack.importService.importDeckFromSpeciesNames(
        name: 'Reviewed',
        description: '',
        scientificNames: ['Prionace glauca'],
        subdecks: const [
          CreateSubdeck(
            id: 'corals',
            name: 'Corals',
            speciesNames: {'Prionace glauca'},
            learningMode: LearningMode.genus,
          ),
        ],
      );

      expect(await modesOf(created.deckId), [LearningMode.genus]);
    });
  });
}
