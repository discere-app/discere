import 'package:discere/catalog/model/classification.dart';
import 'package:discere/catalog/model/species.dart';
import 'package:discere/catalog/model/species_with_local_images.dart';
import 'package:discere/catalog/service/watchlist_service.dart';
import 'package:discere/l10n/app_localizations.dart';
import 'package:discere/learning/flashcard/flashcard_widget.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/subdeck.dart';
import 'package:discere/shared/l10n/app_localizations_delegates.dart';
import 'package:discere/shared/model/language.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

SpeciesWithLocalImages _card(String id) => SpeciesWithLocalImages(
  Species(
    id,
    id,
    'fishbase',
    'cervicornis',
    const {},
    Classification(
      'Acropora',
      const {},
      null,
      'Acroporidae',
      const {},
      'Scleractinia',
      const {},
      'Anthozoa',
      const {},
      null,
    ),
    const [],
  ),
  const [],
);

/// A family deck whose `corals` subdeck asks `coral` by genus.
final _reef = DeckLearningModes.of(
  LearningMode.family,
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
  TestWidgetsFlutterBinding.ensureInitialized();

  late WatchlistService watchlistService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    watchlistService = WatchlistService(await SharedPreferences.getInstance());
  });

  Future<void> pumpCard(
    WidgetTester tester,
    String speciesId,
    DeckLearningModes modes,
  ) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<WatchlistService>.value(
        value: watchlistService,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: FlashcardWidget(
              speciesWithLocalImage: _card(speciesId),
              language: Language.en,
              learningModes: modes,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('the rank a card asks for', () {
    testWidgets('a card of a subdeck in another mode names that mode\'s rank '
        'on its front, and answers in it on its back', (tester) async {
      await pumpCard(tester, 'coral', _reef);

      expect(find.text('Genus?'), findsOneWidget);

      await tester.tap(find.text('Genus?'));
      await tester.pumpAndSettle();

      expect(find.text('Genus?'), findsNothing);
      expect(find.text('Acropora'), findsWidgets);
    });

    testWidgets('a card outside it names the deck\'s rank', (tester) async {
      await pumpCard(tester, 'fish', _reef);

      expect(find.text('Family?'), findsOneWidget);
    });

    testWidgets('a deck asking every species for the species names none', (
      tester,
    ) async {
      await pumpCard(
        tester,
        'fish',
        const DeckLearningModes.uniform(LearningMode.species),
      );

      expect(find.byKey(const Key('flashcard_asked_rank')), findsNothing);
    });
  });
}
