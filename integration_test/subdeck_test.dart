import 'package:discere/learning/decks/edit/subdeck_section.dart';
import 'package:discere/learning/decks/edit/subdeck_target_sheet.dart';
import 'package:discere/learning/flashcard/asked_rank_badge.dart';
import 'package:discere/learning/flashcard/flashcard_widget.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/service/decks_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'test_utils.dart';

const _deckName = 'Reef Levels';

/// A shared deck with two subdecks, as the text import receives it.
const _deckJson =
    '''
{
  "name": "$_deckName",
  "description": "",
  "speciesNames": ["Amphiprion ocellaris", "Carcharodon carcharias",
                   "Rhincodon typus"],
  "subdecks": [
    {"id": "reef", "name": "Reef", "speciesNames": ["Amphiprion ocellaris"]},
    {"id": "sharks", "name": "Sharks",
     "speciesNames": ["Carcharodon carcharias", "Rhincodon typus"]}
  ]
}
''';

/// A family deck whose third subdeck asks by genus — the shape of the reef
/// decks' corals, with a species of the test fixture standing in for them.
const _mixedDeckJson =
    '''
{
  "name": "$_deckName",
  "description": "",
  "learningMode": "family",
  "speciesNames": ["Amphiprion ocellaris", "Carcharodon carcharias",
                   "Rhincodon typus"],
  "subdecks": [
    {"id": "reef", "name": "Reef", "speciesNames": ["Amphiprion ocellaris"]},
    {"id": "corals", "name": "Corals", "learningMode": "genus",
     "speciesNames": ["Rhincodon typus"]}
  ]
}
''';

Future<void> _importDeck(
  WidgetTester tester, {
  String deckJson = _deckJson,
}) async {
  // Import the deck through the text tab.
  await tester.tap(find.byKey(const ValueKey('main_fab')));
  await safePumpAndSettle(tester);
  await tester.tap(
    find.byIcon(Icons.download_for_offline_outlined).first,
  );
  // pump() first: the Online tab opens with a loading spinner.
  await tester.pump(const Duration(milliseconds: 500));
  await safePumpAndSettle(tester);
  await tapWhenHitTestable(
    tester,
    find.byKey(const ValueKey('import_tab_text')),
  );
  await safePumpAndSettle(tester);
  await tester.enterText(
    find.byKey(const ValueKey('import_text_field')),
    deckJson,
  );
  await tester.tap(find.byKey(const ValueKey('import_text_button')));
  await waitForFinder(
    tester,
    find.byKey(const Key('create_deck_name_field')),
  );
  final submitButton = find.byKey(
    const ValueKey('create_deck_submit_button'),
  );
  await tester.scrollUntilVisible(
    submitButton,
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tapWhenHitTestable(tester, submitButton);
  await tester.pump(const Duration(milliseconds: 500));
  await dismissDownloadDialog(tester);
  await waitForFinder(tester, find.text(_deckName));
}

/// Opens the deck's review session, activating the deck when it asks to.
Future<void> _openSession(WidgetTester tester) async {
  await openDeck(tester, _deckName);
  final activation = find.byKey(const Key('activation_dialog_title'));
  if (activation.evaluate().isNotEmpty) {
    await tapWhenHitTestable(
      tester,
      find.byKey(const Key('activation_dialog_yes_button')),
    );
    await waitForAbsence(
      tester,
      activation,
      description: 'the activation dialog to close',
    );
  }
}

void main() {
  initializeIntegrationTest();

  group('subdecks', () {
    setUp(() async {
      await resetTestState();
    });

    testWidgets(
      'a switched-off subdeck keeps its species out of the review session',
      (tester) async {
        await startApp(
          tester,
          notificationService: createMockNotificationService(),
        );

        await _importDeck(tester);

        // Switch the sharks off and save.
        await openEditDeck(tester);
        final sharksSwitch = find.byKey(
          const Key('edit_deck_subdeck_switch_sharks'),
          skipOffstage: false,
        );
        await waitForFinder(
          tester,
          sharksSwitch,
          description: 'the subdeck switches',
        );
        await tester.ensureVisible(sharksSwitch);
        await safePumpAndSettle(tester);
        await tester.tap(sharksSwitch);
        await safePumpAndSettle(tester);
        await tester.tap(find.byKey(const Key('edit_deck_save_button')));
        await safePumpAndSettle(tester);
        await waitForAbsence(
          tester,
          find.byKey(const Key('edit_deck_save_button')),
          description: 'Edit Deck to close after saving',
        );

        // The sharks stay in the deck, with their progress — they are only
        // no cards.
        final decksService = Provider.of<DecksService>(
          tester.element(find.byType(MaterialApp)),
          listen: false,
        );
        final deck = (await decksService.getAllDecks()).singleWhere(
          (d) => d.stored.name == _deckName,
        );
        final species = await decksService.getSpeciesByDeckId(deck.stored.id!);
        expect(species, hasLength(3));

        // The session holds the reef species alone.
        await _openSession(tester);
        await waitForFinder(
          tester,
          find.byIcon(Icons.thumb_up_rounded),
          description: 'the first card',
        );
        final card = tester.widget<FlashcardWidget>(
          find.byType(FlashcardWidget),
        );
        expect(
          card.speciesWithLocalImage.species.getBinomialName(),
          'Amphiprion ocellaris',
        );

        await tapWhenHitTestable(tester, find.byIcon(Icons.thumb_up_rounded));
        await safePumpAndSettle(tester);
        await waitForFinder(
          tester,
          find.byKey(const Key('no_more_cards_dialog_title')),
          description: 'the session to end after its one card',
        );
      },
      timeout: integrationTestTimeout,
    );

    testWidgets(
      'species assigned to a new subdeck leave the session with its switch',
      (tester) async {
        await startApp(
          tester,
          notificationService: createMockNotificationService(),
        );
        await _importDeck(tester);

        await openEditDeck(tester);
        final addButton = find.byKey(
          const Key('edit_deck_subdeck_add_button'),
          skipOffstage: false,
        );
        await waitForFinder(
          tester,
          addButton,
          description: 'the add-subdeck button',
        );
        await tester.ensureVisible(addButton);
        await safePumpAndSettle(tester);
        await tester.tap(addButton);
        await safePumpAndSettle(tester);
        await tester.enterText(
          find.byKey(const Key('edit_deck_subdeck_name_field')),
          'Giants',
        );
        await safePumpAndSettle(tester);
        await tapWhenHitTestable(
          tester,
          find.byKey(const Key('edit_deck_subdeck_name_confirm_button')),
        );
        // The dialog's text field holds the same name, so the subdeck counts
        // as listed only once the dialog is gone and the name shows up inside
        // the subdeck section.
        await waitForAbsence(
          tester,
          find.byKey(const Key('edit_deck_subdeck_name_field')),
          description: 'the subdeck name dialog to close',
        );
        final giantsInSection = find.descendant(
          of: find.byType(SubdeckSection, skipOffstage: false),
          matching: find.text('Giants', skipOffstage: false),
        );
        await waitForFinder(
          tester,
          giantsInSection,
          description: 'the new subdeck',
        );

        // Assign the whale shark to it by selecting it in the species list.
        const whaleShark = 'discere:species:1872';
        final whaleSharkRow = find.byKey(
          const ValueKey(whaleShark),
          skipOffstage: false,
        );
        await tester.ensureVisible(whaleSharkRow);
        await safePumpAndSettle(tester);
        await longPressWhenHitTestable(
          tester,
          whaleSharkRow,
          description: 'the whale shark row',
        );
        await tapWhenHitTestable(
          tester,
          find.byKey(const Key('edit_deck_selection_assign_button')),
          description: 'the selection app bar',
        );
        await safePumpAndSettle(tester);
        await tapWhenHitTestable(
          tester,
          find.descendant(
            of: find.byType(SubdeckTargetSheet),
            matching: find.text('Giants'),
          ),
          description: 'the new subdeck in the target sheet',
        );
        await waitForFinder(
          tester,
          find.byKey(const Key('edit_deck_species_subdeck_$whaleShark')),
          description: 'the row showing its new subdeck',
        );
        await safePumpAndSettle(tester);

        // Switch it off and save.
        final giantsSwitch = find.ancestor(
          of: giantsInSection,
          matching: find.byType(SwitchListTile, skipOffstage: false),
        );
        await tester.ensureVisible(giantsSwitch);
        await safePumpAndSettle(tester);
        await tapWhenHitTestable(
          tester,
          giantsSwitch,
          description: 'the new subdeck switch',
        );
        await safePumpAndSettle(tester);
        await tester.tap(find.byKey(const Key('edit_deck_save_button')));
        await safePumpAndSettle(tester);
        await waitForAbsence(
          tester,
          find.byKey(const Key('edit_deck_save_button')),
          description: 'Edit Deck to close after saving',
        );

        // The session holds the two others, and never the whale shark.
        await _openSession(tester);
        final seen = <String>{};
        for (var card = 0; card < 2; card++) {
          await waitForFinder(
            tester,
            find.byIcon(Icons.thumb_up_rounded),
            description: 'card ${card + 1}',
          );
          seen.add(
            tester
                .widget<FlashcardWidget>(find.byType(FlashcardWidget))
                .speciesWithLocalImage
                .species
                .getBinomialName(),
          );
          await tapWhenHitTestable(tester, find.byIcon(Icons.thumb_up_rounded));
          await safePumpAndSettle(tester);
        }
        expect(seen, {'Amphiprion ocellaris', 'Carcharodon carcharias'});
        await waitForFinder(
          tester,
          find.byKey(const Key('no_more_cards_dialog_title')),
          description: 'the session to end after its two cards',
        );
      },
      timeout: integrationTestTimeout,
    );
    testWidgets(
      'a subdeck in another mode asks its species in it, in one session with '
      'the deck\'s',
      (tester) async {
        await startApp(
          tester,
          notificationService: createMockNotificationService(),
        );
        await _importDeck(tester, deckJson: _mixedDeckJson);

        await _openSession(tester);
        final askedRanks = <String, LearningMode>{};
        for (var card = 0; card < 3; card++) {
          await waitForFinder(
            tester,
            find.byIcon(Icons.thumb_up_rounded),
            description: 'card ${card + 1}',
          );
          final species = tester
              .widget<FlashcardWidget>(find.byType(FlashcardWidget))
              .speciesWithLocalImage
              .species;
          askedRanks[species.getBinomialName()] = tester
              .widget<AskedRankBadge>(find.byType(AskedRankBadge))
              .learningMode;
          await tapWhenHitTestable(tester, find.byIcon(Icons.thumb_up_rounded));
          await safePumpAndSettle(tester);
        }

        expect(askedRanks, {
          'Amphiprion ocellaris': LearningMode.family,
          'Carcharodon carcharias': LearningMode.family,
          'Rhincodon typus': LearningMode.genus,
        });
      },
      timeout: integrationTestTimeout,
    );
  });
}
