import 'dart:async';
import 'dart:math' as math;

import 'package:discere/catalog/model/species_with_local_images.dart';
import 'package:discere/learning/flashcard/asked_rank_badge.dart';
import 'package:discere/learning/flashcard/asked_rank_presenter.dart';
import 'package:discere/learning/flashcard/flashcard_back_content.dart';
import 'package:discere/learning/flashcard/flashcard_front.dart';
import 'package:discere/learning/flashcard/flashcard_multiple_choice_front.dart';
import 'package:discere/learning/flashcard/flip_swipe_detector.dart';
import 'package:discere/learning/flashcard/multiple_choice_option.dart';
import 'package:discere/learning/model/deck_learning_modes.dart';
import 'package:discere/learning/model/learning_mode.dart';
import 'package:discere/learning/model/name_type.dart';
import 'package:discere/learning/model/review_mode.dart';
import 'package:discere/shared/extensions/localization_extension.dart';
import 'package:discere/shared/model/language.dart';
import 'package:discere/theme/app_spacing.dart';
import 'package:material_ui/material_ui.dart';

/// Delay between an answer tap in multiple-choice mode and automatically
/// flipping to the back content, so the user sees the correct/incorrect
/// highlight on the tapped tile before the reveal.
const Duration _multipleChoiceRevealDelay = Duration(milliseconds: 600);

/// How long a full (1.0 turns / 180°) settle animation takes — a tap-
/// triggered flip always covers this whole distance; a drag-release settle
/// is scaled down from it in proportion to however much is actually left
/// to travel (see [FlashcardWidgetState._animateTurnsTo]), so completing a
/// drag from near the midpoint doesn't feel sluggish.
const Duration _fullSettleDuration = Duration(milliseconds: 500);
const int _minSettleDurationMs = 120;

/// Fraction of the card's own width/height a drag needs to cover before
/// releasing completes the flip instead of springing back.
const double _dragCommitThreshold = 0.3;

class FlashcardWidget extends StatefulWidget {
  final SpeciesWithLocalImages speciesWithLocalImage;
  final Language language;

  /// What each card of the session asks for: this card asks in its
  /// species' mode, and the front names it where [AskedRankPresenter] says
  /// the card needs that.
  final DeckLearningModes learningModes;
  final NameType nameType;
  final ReviewMode reviewMode;
  final List<MultipleChoiceOption> multipleChoiceOptions;

  /// Forwarded to [FlashcardFront] — see its doc for what this means.
  final bool isFlipFallback;

  /// Forwarded to [FlashcardBackContent] — see its doc for what this means.
  final bool namesMayStillRefine;

  /// Grades the tapped answer. The Continue button awaits this future before
  /// advancing, so the card can never advance before grading is persisted.
  final Future<void> Function(bool isCorrect)? onMultipleChoiceAnswered;
  final VoidCallback? onContinue;
  final Future<void> Function(String speciesId)? onRemoveSpecies;
  final GlobalKey? watchlistKey;
  final GlobalKey? imageKey;
  final GlobalKey? optionsKey;

  /// Called once the card's own [FlashcardFlipController] exists (in
  /// [State.initState]) — lets an ancestor (DeckPage) drive the same flip
  /// from a region it owns itself, e.g. the grading-button rail, which
  /// isn't part of this widget. See [FlashcardWidgetState.flipController].
  final ValueChanged<FlashcardFlipController>? onFlipControllerReady;

  const FlashcardWidget({
    required this.speciesWithLocalImage,
    required this.language,
    this.learningModes = const DeckLearningModes.uniform(LearningMode.species),
    this.nameType = NameType.commonName,
    this.reviewMode = ReviewMode.flip,
    this.multipleChoiceOptions = const [],
    this.isFlipFallback = false,
    this.namesMayStillRefine = false,
    this.onMultipleChoiceAnswered,
    this.onContinue,
    this.onRemoveSpecies,
    this.watchlistKey,
    this.imageKey,
    this.optionsKey,
    this.onFlipControllerReady,
    super.key,
  });

  @override
  FlashcardWidgetState createState() => FlashcardWidgetState();
}

class FlashcardWidgetState extends State<FlashcardWidget>
    with SingleTickerProviderStateMixin {
  /// Current rotation, in half-turns (1.0 == 180°, one full flip) —
  /// continuous rather than an integer so it can track a drag 1:1 under the
  /// finger in real time, not just jump between settled front/back states.
  double _turns = 0;
  Axis _flipAxis = Axis.horizontal;
  late final AnimationController _settleController;
  Animation<double>? _settleAnimation;

  /// Non-null for the duration of an active drag — the [_turns] value it
  /// started at. Drag distance is measured relative to this, and it's also
  /// what decides which content is showing (see [build]): content stays
  /// whatever it was when the drag began until the drag ends and a settle
  /// animation actually crosses the midpoint, rather than swapping mid-
  /// gesture, which would tear down and rebuild the front/back subtree the
  /// active drag's own gesture detector lives in.
  double? _dragStartTurns;

  /// Total pixel movement along the locked axis since the drag began — the
  /// gesture reports per-frame deltas, not a running total, so this has to
  /// accumulate them itself.
  double _dragAccumulatedPixels = 0;
  BoxConstraints? _constraints;

  MultipleChoiceOption? _selectedOption;
  Timer? _revealTimer;

  /// Set once the post-answer auto-flip (scheduled by [_revealTimer]) has
  /// actually fired — gates when MC mode's front exposes a flip gesture of
  /// its own (see [_buildFront]). Gating on this rather than on
  /// `_selectedOption != null` avoids a race where a manual flip during the
  /// [_multipleChoiceRevealDelay] window would leave [_revealTimer] to fire
  /// later and flip a second, unwanted time.
  bool _answerRevealed = false;

  /// The pending grading call for the current answer, if any. The Continue
  /// button awaits this before advancing, so a slow grading write can never
  /// be raced by the user tapping Continue.
  Future<void>? _gradingFuture;

  /// Set by the first Continue tap, so that only that tap advances. Advancing
  /// is async and the next card replaces this one only once it is done — a
  /// second tap in between would advance a second time and skip a card.
  /// Like [_selectedOption], it belongs to this card and is cleared when
  /// another card takes its place.
  bool _isLeavingCard = false;

  bool get _isMultipleChoice => widget.reviewMode == ReviewMode.multipleChoice;

  String get _speciesId => widget.speciesWithLocalImage.species.id;

  FlashcardFlipController get flipController => FlashcardFlipController(
    onTap: _flip,
    onDragStart: _handleDragStart,
    onDragUpdate: _handleDragUpdate,
    onDragEnd: _handleDragEnd,
  );

  @override
  void initState() {
    super.initState();
    _settleController = AnimationController(
      vsync: this,
      duration: _fullSettleDuration,
    )..addListener(_onSettleTick);
    widget.onFlipControllerReady?.call(flipController);
  }

  void _onSettleTick() {
    final animation = _settleAnimation;
    if (animation == null) return;
    setState(() => _turns = animation.value);
  }

  void _animateTurnsTo(double target) {
    final remaining = (target - _turns).abs();
    final durationMs = (remaining * _fullSettleDuration.inMilliseconds).clamp(
      _minSettleDurationMs,
      _fullSettleDuration.inMilliseconds,
    );
    _settleController.duration = Duration(milliseconds: durationMs.round());
    _settleAnimation = Tween<double>(begin: _turns, end: target).animate(
      CurvedAnimation(parent: _settleController, curve: Curves.easeOut),
    );
    _settleController.forward(from: 0);
  }

  void _flip() => _animateTurnsTo(_turns + 1);

  void _handleDragStart(Axis axis) {
    _settleController.stop();
    setState(() {
      _flipAxis = axis;
      _dragStartTurns = _turns;
      _dragAccumulatedPixels = 0;
    });
  }

  void _handleDragUpdate(Axis axis, double axisDelta) {
    final start = _dragStartTurns;
    final constraints = _constraints;
    if (start == null || constraints == null) return;
    final extent = axis == Axis.horizontal
        ? constraints.maxWidth
        : constraints.maxHeight;
    if (extent <= 0) return;
    _dragAccumulatedPixels += axisDelta;
    setState(() {
      _turns = start + _dragAccumulatedPixels / extent;
    });
  }

  void _handleDragEnd() {
    final start = _dragStartTurns;
    if (start == null) return;
    _dragStartTurns = null;
    final dragged = _turns - start;
    final target = dragged.abs() >= _dragCommitThreshold
        ? start + (dragged.isNegative ? -1 : 1)
        : start;
    _animateTurnsTo(target);
  }

  void _handleOptionSelected(MultipleChoiceOption option) {
    if (_selectedOption != null) return;
    setState(() {
      _selectedOption = option;
    });
    _gradingFuture = widget.onMultipleChoiceAnswered?.call(option.isCorrect);
    _revealTimer = Timer(_multipleChoiceRevealDelay, () {
      if (!mounted) return;
      setState(() => _answerRevealed = true);
      _animateTurnsTo(_turns + 1);
    });
  }

  Future<void> _handleContinuePressed() async {
    if (_isLeavingCard) return;
    _isLeavingCard = true;
    await _gradingFuture;
    if (mounted) widget.onContinue?.call();
  }

  @override
  void dispose() {
    _revealTimer?.cancel();
    _settleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ThemeData theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        _constraints = constraints;
        final angle = _turns * math.pi;
        // Perspective, so the rotation direction is actually visible (a
        // purely orthographic rotateY/rotateX looks identical whichever
        // way it turns) — needed for the drag/swipe direction to visibly
        // match the way the card turns.
        final transform = Matrix4.identity()..setEntry(3, 2, 0.001);
        if (_flipAxis == Axis.horizontal) {
          transform.rotateY(angle);
        } else {
          transform.rotateX(angle);
        }
        // While actively dragging, keep showing whatever content the drag
        // started on (see [_dragStartTurns]'s doc) instead of swapping
        // in/out based on the live angle — that's only safe once the drag
        // has ended and a settle animation is driving [_turns] instead.
        final showingBack = _dragStartTurns != null
            ? _dragStartTurns!.round().isOdd
            : math.cos(angle) < 0;
        final isFullBleedFront = !showingBack && !_isMultipleChoice;
        final card = Transform(
          alignment: Alignment.center,
          transform: transform,
          child: Container(
            margin: isFullBleedFront
                ? EdgeInsets.zero
                : AppSpacing.paddingS20All,
            width: constraints.maxWidth,
            decoration: isFullBleedFront
                ? BoxDecoration(color: theme.cardTheme.color ?? theme.cardColor)
                : BoxDecoration(
                    border: Border.all(
                      color: theme.colorScheme.primary.withValues(alpha: 0.2),
                    ),
                    color: theme.cardTheme.color ?? theme.cardColor,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.2),
                        blurRadius: 10,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
            child: ClipRRect(
              borderRadius: isFullBleedFront
                  ? BorderRadius.zero
                  : BorderRadius.circular(15),
              child: showingBack ? _buildBack() : _buildFront(),
            ),
          ),
        );

        // Both front (FlashcardFront) and back (FlashcardBackContent) wire
        // up their own tap/drag-to-flip internally now, rather than being
        // wrapped wholesale here — each needs to carve out its own
        // exceptions (front: the image, which is its own tap/drag target;
        // back: the names-may-refine info badge, which must win over the
        // ambient flip gesture on tap). MC mode never flips via gesture at
        // all, so its front/back both simply ignore flipController.
        return card;
      },
    );
  }

  /// The front, with the rank the card asks for over its top left corner —
  /// across from the watchlist button, and clear of the photo's own
  /// controls in every layout. It takes no touch: a tap there does what it
  /// does on the front beneath it.
  Widget _buildFront() {
    final front = _buildFrontContent();
    final askedRank = const AskedRankPresenter().askedRankOf(
      widget.learningModes,
      _speciesId,
    );
    if (askedRank == null) return front;
    return Stack(
      fit: StackFit.expand,
      children: [
        front,
        Positioned(
          top: AppSpacing.s12,
          left: AppSpacing.s12,
          child: IgnorePointer(child: AskedRankBadge(learningMode: askedRank)),
        ),
      ],
    );
  }

  Widget _buildFrontContent() {
    if (_isMultipleChoice) {
      return FlashcardMultipleChoiceFront(
        speciesWithLocalImages: widget.speciesWithLocalImage,
        watchlistKey: widget.watchlistKey,
        imageKey: widget.imageKey,
        optionsKey: widget.optionsKey,
        options: widget.multipleChoiceOptions,
        selectedOption: _selectedOption,
        onOptionSelected: _handleOptionSelected,
        onRemoveSpecies: widget.onRemoveSpecies,
        // Only reachable via gesture once the solution has been revealed —
        // see the field's doc.
        flipController: _answerRevealed ? flipController : null,
      );
    }
    return FlashcardFront(
      speciesWithLocalImages: widget.speciesWithLocalImage,
      watchlistKey: widget.watchlistKey,
      imageKey: widget.imageKey,
      onRemoveSpecies: widget.onRemoveSpecies,
      flipController: flipController,
      isFlipFallback: widget.isFlipFallback,
    );
  }

  Widget _buildBack() {
    return FlashcardBackContent(
      speciesWithLocalImages: widget.speciesWithLocalImage,
      language: widget.language,
      learningMode: widget.learningModes.modeOf(_speciesId),
      nameType: widget.nameType,
      namesMayStillRefine: widget.namesMayStillRefine,
      watchlistKey: widget.watchlistKey,
      // The back is only ever reached once the solution has been revealed
      // (MC's front doesn't expose a flip gesture before that — see
      // FlashcardMultipleChoiceFront.flipController's doc), so it's always
      // safe to let the user flip it back and forth from here too.
      flipController: flipController,
      footer: _isMultipleChoice ? _buildContinueButton() : null,
      // The back's own counter-rotation (undoing the mirroring from
      // whichever axis got it here) must match the axis the drag/tap that
      // revealed it actually used, in both modes now that MC can flip via
      // gesture too — see FlashcardMultipleChoiceFront.flipController's doc.
      flipAxis: _flipAxis,
    );
  }

  Widget _buildContinueButton() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.s20,
        0,
        AppSpacing.s20,
        AppSpacing.s20,
      ),
      child: SizedBox(
        width: double.infinity,
        child: FilledButton(
          onPressed: widget.onContinue == null ? null : _handleContinuePressed,
          style: FilledButton.styleFrom(
            padding: AppSpacing.buttonPaddingVertical,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            // Only the font is the theme's button text: its labelLarge
            // geometry (line height, letter spacing) would resize the button.
            textStyle: TextStyle(
              fontFamily: Theme.of(context).textTheme.labelLarge?.fontFamily,
              fontWeight: FontWeight.bold,
              fontSize: 15,
            ),
          ),
          child: Text(context.loc.flashcardContinueButton),
        ),
      ),
    );
  }

  @override
  void didUpdateWidget(covariant FlashcardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.speciesWithLocalImage != oldWidget.speciesWithLocalImage) {
      _revealTimer?.cancel();
      _gradingFuture = null;
      _isLeavingCard = false;
      _settleController.stop();
      _dragStartTurns = null;
      setState(() {
        _turns = 0;
        _flipAxis = Axis.horizontal;
        _selectedOption = null;
        _answerRevealed = false;
      });
    }
  }
}
