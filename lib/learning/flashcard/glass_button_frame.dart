import 'package:material_ui/material_ui.dart';

/// The dark, translucent glass of the flashcard's controls that sit over an
/// image, so they stay readable on any photo, light or dark. Every such
/// control takes it from here in its own [shape].
ShapeDecoration flashcardGlassDecoration(OutlinedBorder shape) {
  return ShapeDecoration(
    color: Colors.black.withValues(alpha: 0.35),
    shape: shape.copyWith(
      side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
    ),
  );
}

/// The round glass backdrop ([flashcardGlassDecoration]) of the flashcard's
/// buttons that sit over an image.
class GlassButtonFrame extends StatelessWidget {
  final Widget child;

  const GlassButtonFrame({required this.child, super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: flashcardGlassDecoration(const CircleBorder()),
      child: child,
    );
  }
}
