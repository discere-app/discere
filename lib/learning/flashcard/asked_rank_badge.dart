import 'package:discere/learning/decks/learning_mode_style.dart';
import 'package:discere/learning/flashcard/glass_button_frame.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/shared/extensions/localization_extension.dart';
import 'package:discere/theme/app_spacing.dart';
import 'package:material_ui/material_ui.dart';

/// Names the rank a card asks for — "Genus?" — on its front, where
/// [AskedRankPresenter] says the card needs it.
///
/// Sits over the photo, so it takes the glass of the card's other controls
/// there ([flashcardGlassDecoration]) rather than a theme surface, as a pill
/// where the buttons are round.
class AskedRankBadge extends StatelessWidget {
  final LearningMode learningMode;

  const AskedRankBadge({required this.learningMode, super.key});

  static const _style = LearningModeStyle();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      key: const Key('flashcard_asked_rank'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.s12,
        vertical: AppSpacing.s8,
      ),
      decoration: flashcardGlassDecoration(const StadiumBorder()),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(_style.iconFor(learningMode), size: 16, color: Colors.white),
          AppSpacing.widthS8,
          Text(
            _labelFor(context),
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ],
      ),
    );
  }

  String _labelFor(BuildContext context) => switch (learningMode) {
    LearningMode.species => context.loc.flashcardAskedRankSpecies,
    LearningMode.genus => context.loc.flashcardAskedRankGenus,
    LearningMode.family => context.loc.flashcardAskedRankFamily,
  };
}
