import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'monetization/paywall_copy.dart';
import 'theme.dart';

/// What a sheet becomes on a phone held sideways, where a bottom sheet would
/// be a letterbox: a full-height panel that slides in from the right, with the
/// song still showing beside it and an X that's always in view.
///
/// It copes with being turned upright while open: it stays a panel on the
/// right, clear of the status bar.
Future<T?> showSidePanel<T>(
  BuildContext context, {
  required String title,
  Color color = Toy.header,
  Color titleColor = Toy.text,
  Color background = Colors.white,
  required WidgetBuilder builder,
}) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: true,
  barrierLabel: PaywallCopy.of(context).close,
  barrierColor: kPanelScrim,
  transitionDuration: MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 220),
  transitionBuilder: (_, animation, _, child) => SlideTransition(
    position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(
      CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      ),
    ),
    child: child,
  ),
  pageBuilder: (context, _, _) {
    final pad = MediaQuery.paddingOf(context);
    final width = MediaQuery.sizeOf(context).width;
    return Align(
      alignment: Alignment.centerRight,
      child: SizedBox(
        width: math.min(kPanelWidth + pad.right, width - 40),
        height: double.infinity,
        child: SidePanel(
          title: title,
          color: color,
          titleColor: titleColor,
          background: background,
          onClose: () => Navigator.of(context).pop(),
          child: Builder(builder: builder),
        ),
      ),
    );
  },
);

/// How wide a panel is, before the side inset its colour runs into.
const double kPanelWidth = 401;

const Color kPanelScrim = Color(0x6B000000);

/// The panel itself: a title band with an X, over [child], which fills the
/// rest. Attached to the right edge of the window, or with [fromLeft] to the
/// control rail on the left.
class SidePanel extends StatelessWidget {
  const SidePanel({
    super.key,
    required this.title,
    this.titleStyle,
    required this.color,
    this.titleColor = Toy.text,
    required this.background,
    required this.onClose,
    this.fromLeft = false,
    required this.child,
  });

  final String title;
  final TextStyle? titleStyle;
  final Color color;
  final Color titleColor;
  final Color background;
  final VoidCallback onClose;
  final bool fromLeft;
  final Widget child;

  static const double headerHeight = 52;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final right = fromLeft ? 0.0 : pad.right;
    final top = fromLeft ? 0.0 : pad.top;
    BorderRadius corners(double r) => BorderRadius.horizontal(
      left: Radius.circular(fromLeft ? 0 : r),
      right: Radius.circular(fromLeft ? r : 0),
    );
    return Semantics(
      container: true,
      explicitChildNodes: true,
      child: DecoratedBox(
        decoration: BoxDecoration(color: Toy.text, borderRadius: corners(22)),
        child: Padding(
          padding: EdgeInsets.only(
            left: fromLeft ? 0 : 3,
            right: fromLeft ? 3 : 0,
          ),
          child: ClipRRect(
            borderRadius: corners(19),
            child: Material(
              color: background,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    height: headerHeight + top,
                    color: color,
                    padding: EdgeInsets.fromLTRB(20, top, right + 8, 0),
                    child: Row(
                      children: [
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              title,
                              style: titleStyle ?? Toy.label(10, titleColor),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _CloseButton(color: titleColor, onTap: onClose),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(right: right),
                      child: MediaQuery.removePadding(
                        context: context,
                        removeLeft: true,
                        removeTop: true,
                        removeRight: true,
                        child: child,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _CloseButton extends StatelessWidget {
  const _CloseButton({required this.color, required this.onTap});

  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: PaywallCopy.of(context).close,
    onTap: onTap,
    child: ExcludeSemantics(
      child: InkResponse(
        onTap: onTap,
        radius: 24,
        child: SizedBox.square(
          dimension: 46,
          child: Icon(Icons.close_rounded, size: 26, color: color),
        ),
      ),
    ),
  );
}

/// The inside of a button that has a set size: its emoji (or [icon]) and label,
/// one over the other or [across], shrunk to fit when the text is large.
class ToyFace extends StatelessWidget {
  const ToyFace({
    super.key,
    this.emoji,
    this.icon,
    required this.label,
    required this.style,
    this.across = false,
    this.locked = false,
  });

  final String? emoji;
  final IconData? icon;
  final String label;
  final TextStyle style;
  final bool across;
  final bool locked;

  @override
  Widget build(BuildContext context) => Center(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Flex(
        direction: across ? Axis.horizontal : Axis.vertical,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null)
            Icon(icon, size: 20, color: style.color)
          else if (emoji != null)
            Text(emoji!, style: TextStyle(fontSize: across ? 14 : 17)),
          SizedBox.square(dimension: across ? 6 : 3),
          Text(label.toUpperCase(), style: style),
          if (locked) ...[
            const SizedBox(width: 6),
            const Text('🔒', style: TextStyle(fontSize: 11)),
          ],
        ],
      ),
    ),
  );
}
