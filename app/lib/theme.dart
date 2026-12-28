import 'package:flutter/material.dart';

/// The "toy" palette + widgets, ported from the web app's CSS :root variables
/// and button styling (chunky borders + hard offset shadows + pixel font).
class Toy {
  static const bg = Color(0xFFE0F7FA); // light cyan
  static const panel = Color(0xFFFFF9C4); // pale yellow
  static const header = Color(0xFF81D4FA); // sky blue
  static const accent = Color(0xFFFF4081); // hot pink
  static const highlight = Color(0xFFFFD740); // amber
  static const text = Color(0xFF37474F); // dark blue-grey
  static const line = Color(0xFF90A4AE); // staff line
  static const green = Color(0xFF4CAF50);
  static const red = Color(0xFFF44336);
  static const purple = Color(0xFFAB47BC);
  // The app icon's teal (the middle of its gradient): launch screen, boot
  // splash and emoji picker. Keep in step with flutter_native_splash in pubspec.
  static const brand = Color(0xFF1BD8B0);

  static const font = 'PressStart2P';

  static TextStyle label(double size, [Color color = text]) =>
      TextStyle(fontFamily: font, fontSize: size, color: color, height: 1.4);
}

/// A pill button with the toy look: 3px border, hard offset shadow, pixel font,
/// and a press animation (shadow collapses + sinks, like the web buttons).
class ToyButton extends StatefulWidget {
  final String? label;
  final String? emoji; // optional leading glyph
  final Color color;
  final Color textColor;
  final VoidCallback? onPressed;
  final double fontSize;
  final String? fontFamily; // for a language the pixel font has no letters for
  final EdgeInsets padding;
  final double radius; // corner radius: 30 = pill, smaller = squircle chip
  final String? tooltip; // accessible name + long-press hint (needed for icon-only chips)
  final bool locked; // a Premium feature the user doesn't have yet: trailing 🔒
  final Widget? content; // drawn instead of the emoji + label row, which still name it

  const ToyButton({
    super.key,
    this.label,
    this.emoji,
    this.color = Toy.accent,
    this.textColor = Colors.white,
    required this.onPressed,
    this.fontSize = 9,
    this.fontFamily,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
    this.radius = 30,
    this.tooltip,
    this.locked = false,
    this.content,
  });

  @override
  State<ToyButton> createState() => _ToyButtonState();
}

class _ToyButtonState extends State<ToyButton> {
  bool _down = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final media = MediaQuery.maybeOf(context);
    // iOS "Reduce Motion": snap the press feedback instead of animating it.
    final reduceMotion = media?.disableAnimations ?? false;
    final offset = _down ? 1.0 : 3.0;
    // iOS "Increase Contrast": darken bright fills that carry light text so the
    // label clears WCAG AA (~4.5:1). The default toy palette is left untouched;
    // dark-text buttons (white/amber fills) already have ample contrast.
    var fill = enabled ? widget.color : widget.color.withValues(alpha: 0.5);
    if ((media?.highContrast ?? false) && widget.textColor.computeLuminance() > 0.5) {
      fill = Color.lerp(fill, Colors.black, 0.3)!;
    }
    Widget visual = GestureDetector(
      onTapDown: enabled ? (_) => setState(() => _down = true) : null,
      onTapCancel: enabled ? () => setState(() => _down = false) : null,
      onTapUp: enabled ? (_) => setState(() => _down = false) : null,
      onTap: widget.onPressed,
      child: AnimatedContainer(
        duration: reduceMotion ? Duration.zero : const Duration(milliseconds: 60),
        transform: Matrix4.translationValues(_down ? 2 : 0, _down ? 2 : 0, 0),
        padding: widget.padding,
        decoration: BoxDecoration(
          color: fill,
          borderRadius: BorderRadius.circular(widget.radius),
          border: Border.all(color: Toy.text, width: 3),
          boxShadow: [BoxShadow(color: Toy.text, offset: Offset(offset, offset))],
        ),
        child: widget.content ?? Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.emoji != null) ...[
              Text(widget.emoji!, style: TextStyle(fontSize: widget.fontSize + 5)),
              if (widget.label != null) const SizedBox(width: 6),
            ],
            if (widget.label != null)
              Text(widget.label!.toUpperCase(),
                  style: Toy.label(widget.fontSize, widget.textColor)
                      .copyWith(fontFamily: widget.fontFamily)),
            if (widget.locked) ...[
              const SizedBox(width: 6),
              Text('🔒', style: TextStyle(fontSize: widget.fontSize)),
            ],
          ],
        ),
      ),
    );
    // Long-press hint bubble for icon-only chips (helps sighted users too).
    if (widget.tooltip != null) {
      visual = Tooltip(message: widget.tooltip!, child: visual);
    }
    // Expose ONE clean accessible node: the visible label (or the tooltip for
    // icon-only chips), a Button trait, enabled state, and an activation action.
    // ExcludeSemantics drops the decorative emoji so VoiceOver / Switch Control
    // don't announce e.g. "right-pointing triangle" alongside the label.
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.locked
          ? '${widget.tooltip ?? widget.label}, Premium'
          : widget.tooltip ?? widget.label,
      onTap: enabled ? widget.onPressed : null,
      child: ExcludeSemantics(child: visual),
    );
  }
}

/// A white, chunky-bordered rounded box (the palette "Active" slot, picker items…).
BoxDecoration toyBox({Color fill = Colors.white, double radius = 14, double border = 3, bool shadow = true}) =>
    BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: Toy.text, width: border),
      boxShadow: shadow ? const [BoxShadow(color: Toy.text, offset: Offset(3, 3))] : null,
    );
