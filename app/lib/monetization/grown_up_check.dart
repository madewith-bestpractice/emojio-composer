import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../layout.dart';
import '../theme.dart';
import 'paywall.dart' show SidewaysColumns;
import 'paywall_copy.dart';

/// A number to ask for: 21 to 99, no round tens, and never [last] again.
int grownUpNumber(math.Random random, {int? last}) {
  while (true) {
    final n = (2 + random.nextInt(8)) * 10 + 1 + random.nextInt(9);
    if (n != last) return n;
  }
}

/// Asks for a number written in words, typed as digits, before a purchase
/// starts: the same check as Moving Mask's. Quick for a grown-up, and not
/// something a young child gets past by tapping around. Nothing about it is
/// kept. It brings its own number pad, so no keyboard covers it; a real
/// keyboard works too.
class GrownUpCheck extends StatefulWidget {
  final VoidCallback onPass;

  /// "Not now", or Esc.
  final VoidCallback onCancel;

  const GrownUpCheck({super.key, required this.onPass, required this.onCancel});

  @override
  State<GrownUpCheck> createState() => _GrownUpCheckState();
}

class _GrownUpCheckState extends State<GrownUpCheck> {
  final _random = math.Random();
  final _keys = FocusNode(debugLabel: 'grown-up check');
  late int _number = grownUpNumber(_random);
  late PaywallCopy _copy; // set by build
  String _typed = '';
  bool _wrong = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keys.requestFocus();
    });
  }

  @override
  void dispose() {
    _keys.dispose();
    super.dispose();
  }

  void _type(int digit) {
    if (_typed.length < 2) setState(() => _typed = '$_typed$digit');
  }

  void _delete() {
    if (_typed.isEmpty) return;
    setState(() => _typed = _typed.substring(0, _typed.length - 1));
  }

  void _go() {
    if (_typed.length < 2) return;
    if (_typed == '$_number') return widget.onPass();
    setState(() {
      _number = grownUpNumber(_random, last: _number);
      _typed = '';
      _wrong = true;
    });
  }

  // The digit row by position too: a French keyboard needs Shift for digits.
  static final _digitRow = [
    PhysicalKeyboardKey.digit0,
    PhysicalKeyboardKey.digit1,
    PhysicalKeyboardKey.digit2,
    PhysicalKeyboardKey.digit3,
    PhysicalKeyboardKey.digit4,
    PhysicalKeyboardKey.digit5,
    PhysicalKeyboardKey.digit6,
    PhysicalKeyboardKey.digit7,
    PhysicalKeyboardKey.digit8,
    PhysicalKeyboardKey.digit9,
  ];

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isMetaPressed ||
        keyboard.isControlPressed ||
        keyboard.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      widget.onCancel();
    } else if (key == LogicalKeyboardKey.backspace) {
      _delete();
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      // Enter on a button reached with Tab presses that button.
      if (!node.hasPrimaryFocus) return KeyEventResult.ignored;
      _go();
    } else {
      final typed = event.character ?? '';
      final digit = RegExp(r'^[0-9]$').hasMatch(typed)
          ? int.parse(typed)
          : _digitRow.indexOf(event.physicalKey);
      if (digit < 0) return KeyEventResult.ignored;
      _type(digit);
    }
    return KeyEventResult.handled;
  }

  /// The question, or that the last answer was wrong and here is another.
  /// One thing to a screen reader, which reads it again when it changes.
  Widget _question() {
    final text = _wrong ? _copy.gateWrong : _copy.gateText;
    final words = _copy.inWords(_number);
    return Semantics(
      container: true,
      liveRegion: true,
      label: '$text\n$words',
      excludeSemantics: true,
      child: Column(
        children: [
          Text(
            text,
            textAlign: TextAlign.center,
            style: _copy.style(const TextStyle(fontSize: 14, color: Toy.text)),
          ),
          const SizedBox(height: 12),
          // One line however large the text: a long German number would split.
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(words, style: _copy.label(15)),
          ),
        ],
      ),
    );
  }

  Widget _answer() => Semantics(
    label: _typed.isEmpty
        ? _copy.gateNothingTyped
        : _copy.gateTyped(_typed.split('').join(' ')),
    excludeSemantics: true,
    child: Text(
      [
        for (var i = 0; i < 2; i++) i < _typed.length ? _typed[i] : '–',
      ].join(' '),
      style: _copy.label(18),
    ),
  );

  Widget _key(
    String label,
    VoidCallback? onPressed, {
    Widget? child,
    Color color = Colors.white,
    double size = 14,
  }) => Expanded(
    child: SizedBox(
      height: 48,
      child: ToyButton(
        label: label,
        color: color,
        textColor: Toy.text,
        radius: 14,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        onPressed: onPressed,
        content: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: child ?? Text(label, style: _copy.label(size)),
          ),
        ),
      ),
    ),
  );

  Widget _pad() {
    Widget digit(int n) => _key('$n', () => _type(n));
    final rows = [
      for (final row in const [
        [1, 2, 3],
        [4, 5, 6],
        [7, 8, 9],
      ])
        [for (final n in row) digit(n)],
      [
        _key(
          _copy.gateDelete,
          _typed.isEmpty ? null : _delete,
          child: const Icon(Icons.backspace_rounded, color: Toy.text),
        ),
        digit(0),
        _key(
          _copy.gateGo.toUpperCase(),
          _typed.length < 2 ? null : _go,
          color: Toy.highlight,
          size: 9,
        ),
      ],
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Column(
        spacing: 9,
        children: [for (final keys in rows) Row(spacing: 9, children: keys)],
      ),
    );
  }

  Widget _title() => Text(
    _copy.gateTitle.toUpperCase(),
    textAlign: TextAlign.center,
    style: _copy.label(13),
  );

  Widget _cancel() => TextButton(
    onPressed: widget.onCancel,
    child: Text(_copy.notNow, style: _copy.label(9)),
  );

  @override
  Widget build(BuildContext context) {
    _copy = PaywallCopy.of(context);
    return Focus(
      focusNode: _keys,
      includeSemantics: false,
      onKeyEvent: _onKey,
      child: Semantics(
        // Read out as the screen changes to it.
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        label: _copy.gateTitle,
        child: ComposerLayout.of(context).sideways
            ? SidewaysColumns(
                emoji: '🔢',
                title: _title(),
                left: [
                  const SizedBox(height: 8),
                  Center(child: _question()),
                  const SizedBox(height: 18),
                  Center(child: _answer()),
                ],
                right: [_pad()],
                footer: _cancel(),
              )
            : Container(
                color: Toy.bg,
                width: double.infinity,
                padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('🔢', style: TextStyle(fontSize: 44)),
                      const SizedBox(height: 14),
                      _title(),
                      const SizedBox(height: 14),
                      _question(),
                      const SizedBox(height: 16),
                      _answer(),
                      const SizedBox(height: 16),
                      _pad(),
                      const SizedBox(height: 12),
                      _cancel(),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}
