import 'package:flutter/material.dart';
import 'theme.dart';

/// Boot splash: the Emojio emblem tiled across the brand-teal field, dancing.
/// Each row sways in unison and its neighbours sway the other way, so the whole
/// field grooves side to side. Shown while voices load. (The native launch
/// screen — solid teal + centered logo — sits behind this for the instant
/// before Flutter's first frame.)
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  /// One sway, side to side: a beat at 110 BPM, the composer's own tempo.
  static const beat = Duration(milliseconds: 545);

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  // Starts mid-sway, so the emblems set off from where they'd stand still.
  late final _c = AnimationController(
    vsync: this,
    duration: SplashScreen.beat,
    value: 0.5,
  );
  late final _sway = CurvedAnimation(parent: _c, curve: Curves.easeInOut);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _c.value = 0.5; // centred, upright and still
    } else if (!_c.isAnimating) {
      _c.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _sway.dispose();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Toy.brand,
      body: LayoutBuilder(
        builder: (context, con) {
          const target = 104.0;
          final cols = (con.maxWidth / target).round().clamp(3, 40);
          final cell = con.maxWidth / cols;
          final rows = (con.maxHeight / cell).ceil();
          return Stack(
            children: [
              for (var r = 0; r < rows; r++)
                // A spare emblem off each side, so a sway never bares an edge.
                Positioned(
                  left: -cell,
                  top: r * cell,
                  width: (cols + 2) * cell,
                  height: cell,
                  child: _DancingRow(
                    key: ValueKey('splash-row-$r'),
                    sway: _sway,
                    direction: r.isEven ? 1 : -1,
                    cell: cell,
                    count: cols + 2,
                  ),
                ),
              // Loading cue.
              const Align(
                alignment: Alignment(0, 0.86),
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    color: Toy.text,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// One row of emblems moving as one: across, leaning into the sway, with a
/// little hop through the middle.
class _DancingRow extends StatelessWidget {
  const _DancingRow({
    super.key,
    required this.sway,
    required this.direction,
    required this.cell,
    required this.count,
  });

  final Animation<double> sway; // 0..1, one side to the other
  final int direction; // 1, or -1 for the rows that go the other way
  final double cell;
  final int count;

  @override
  Widget build(BuildContext context) {
    final emblem = Padding(
      padding: EdgeInsets.all(cell * 0.15),
      child: Image.asset(
        'assets/branding/logo.png',
        filterQuality: FilterQuality.medium,
      ),
    );
    return AnimatedBuilder(
      animation: sway,
      child: emblem,
      builder: (context, emblem) {
        final s = (sway.value * 2 - 1) * direction; // -1..1
        final still = MediaQuery.disableAnimationsOf(context);
        final hop = still ? 0.0 : (1 - s * s) * cell * 0.07;
        return Transform.translate(
          offset: Offset(s * cell * 0.2, -hop),
          child: Row(
            children: [
              for (var i = 0; i < count; i++)
                SizedBox.square(
                  dimension: cell,
                  child: Transform.rotate(angle: s * 0.16, child: emblem),
                ),
            ],
          ),
        );
      },
    );
  }
}
