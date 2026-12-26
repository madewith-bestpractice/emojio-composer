// Captures the app's own Android screens for the Google Play pictures, with the
// emoji font Android ships (Noto), no emulator and no build. Runs only when
// EMOJIO_PLAY_RAW names a folder; tool/play_art/run_test.sh sets it, and
// tool/play_art/frame.py puts the captions on.
//
// Everything here is the real app: the songs are demo data, and the MIDI
// keyboard is a stand-in for one that's plugged in.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:emojio/main.dart';
import 'package:emojio/midi/midi_manager.dart';
import 'package:emojio/song.dart';
import 'package:emojio/splash.dart';
import 'package:emojio/staff_painter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fake_purchases.dart';
import '../support/fake_services.dart';

const _emoji = 'Noto Color Emoji';
final _raw = Platform.environment['EMOJIO_PLAY_RAW'];
final _fonts = Platform.environment['EMOJIO_PLAY_FONTS'] ?? '';

/// Android's status bar. The app draws its blue under it; the pictures leave
/// it out, as the live ones do.
const _bar = 24.0;

/// A device's whole screen.
class _Win {
  const _Win(this.name, this.size, this.dpr);
  final String name;
  final Size size;
  final double dpr;
}

const _phone = _Win('phone', Size(412, 714), 3);
const _phoneSmall = _Win('phone', Size(360, 640), 3.4);
const _seven = _Win('seven', Size(960, 600), 2);
const _ten = _Win('ten', Size(1280, 800), 2);

SharedSong _song(double bpm, List<String> palette, List<(String, int, int)> n) =>
    SharedSong(
      bpm: bpm,
      palette: palette,
      notes: [for (final (e, x, y) in n) SongNote(e, x, y)],
    );

// Rows step down the staff from 0 = G5. Every sound here is one of the
// categories that come with the app.
final _hero = _song(
  100,
  ['🐸', '🦄', '🐶', '🐱', '🥁', '👏'],
  const [
    ('🐸', 0, 4), ('🐶', 1, 2), ('🦄', 2, 0), ('🐱', 3, 2), ('🐸', 4, 3), //
    ('🦄', 6, 0), ('🐶', 7, 1), ('🐸', 8, 2), ('🐱', 9, 4), ('🦄', 10, 0),
    ('🐶', 12, 3), ('🐱', 13, 5), ('🐸', 14, 4), ('🦄', 15, 2),
    ('🔔', 1, 6), ('🔔', 3, 6), ('🐷', 5, 5), ('🔔', 7, 5), ('🐷', 11, 5),
    ('🥁', 0, 11), ('👏', 2, 9), ('🥁', 4, 11), ('👏', 6, 9), ('🥁', 8, 11),
    ('👏', 10, 9), ('🥁', 12, 11), ('👏', 14, 9), ('🥁', 3, 12),
    ('🥁', 11, 12),
  ],
);

final _faces = _song(
  112,
  ['😎', '🥳', '😍', '🐻', '🥁', '💥'],
  const [
    ('😎', 0, 7), ('🥳', 1, 5), ('😍', 2, 3), ('🥳', 3, 1), ('😎', 4, 3), //
    ('😍', 5, 5), ('😎', 6, 4), ('🥳', 8, 2), ('😍', 9, 0), ('😎', 10, 2),
    ('🥳', 12, 4), ('😍', 13, 3), ('😎', 14, 5), ('🥳', 15, 7),
    ('🐻', 0, 12), ('🐻', 3, 10), ('🐻', 6, 12), ('🐻', 8, 10), ('🐻', 11, 12),
    ('🐻', 14, 10), ('🥁', 2, 9), ('💥', 4, 9), ('🥁', 6, 9), ('🥁', 10, 9),
    ('💥', 12, 9),
  ],
);

final _library = [
  ('Happy Hop', _hero),
  ('Party Faces', _faces),
  ('Drum Party', _song(126, ['🥁', '👏', '💥', '🪇'], [for (var x = 0; x < 16; x++) ('🥁', x, x % 9)])),
  ('Barnyard Band', _song(96, ['🐔', '🐮', '🐷', '🐴'], [for (var x = 0; x < 16; x += 2) ('🐔', x, x % 7)])),
  ('Bedtime Bells', _song(72, ['🔔', '😴', '🦉', '🎻'], [for (var x = 0; x < 16; x += 3) ('🔔', x, 9 - x ~/ 3)])),
  ('Ocean Waltz', _song(88, ['🐳', '🐬', '🐠', '🦈'], [for (var x = 0; x < 14; x++) ('🐳', x, x % 8)])),
  ('Jungle Jam', _song(118, ['🦁', '🐵', '🐘', '🪘'], [for (var x = 0; x < 13; x++) ('🦁', x, x % 6)])),
];

/// Premium owned, so no 🔒 or trial ribbon in the way.
class _Owned extends FakePurchaseManager {
  @override
  Future<void> init() async {}
  @override
  bool get unlocked => true;
}

/// One USB keyboard, plugged in and connected.
class _Keyboard extends MidiManager {
  @override
  Future<void> init() async {
    devices = [MidiDevice('usb', 'USB MIDI Keyboard', MidiDeviceType.serial, true)];
    status = 'Connected: USB MIDI Keyboard';
    recordArm = true;
  }

  @override
  bool isConnected(MidiDevice d) => true;
}

Future<void> _load(String family, String path) async {
  final f = File(path);
  if (!f.existsSync()) fail('no font at $path');
  await (FontLoader(family)
        ..addFont(Future.value(ByteData.sublistView(f.readAsBytesSync()))))
      .load();
}

Future<void> _boot(WidgetTester t, _Win w, SharedSong song, {bool owned = true}) async {
  t.view
    ..physicalSize = w.size * w.dpr
    ..devicePixelRatio = w.dpr
    ..padding = FakeViewPadding(top: _bar * w.dpr)
    ..viewPadding = FakeViewPadding(top: _bar * w.dpr);
  addTearDown(t.view.reset);
  noSharedLinks(t);
  var id = 0;
  final now = DateTime.now();
  final base = fakeServices(
    library: [
      for (final (name, s) in _library)
        Song.fresh(name: name, bpm: s.bpm, palette: s.palette, selectedEmoji: s.palette.first)
          ..notes = s.notes
          ..updatedAt = now.subtract(Duration(hours: 1 + 5 * id++)).millisecondsSinceEpoch,
    ],
  );
  await t.pumpWidget(
    MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: emojioTheme(fontFamilyFallback: const [_emoji, 'Roboto']),
      home: HarnessPage(
        key: UniqueKey(),
        services: ComposerServices(
          engine: base.engine,
          library: base.library,
          trial: base.trial,
          purchases: owned ? _Owned() : base.purchases,
          midi: _Keyboard(),
          song: song,
        ),
      ),
    ),
  );
  for (var i = 0; i < 200 && find.byType(SplashScreen).evaluate().isNotEmpty; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await t.pump(const Duration(milliseconds: 50));
  }
  expect(find.byType(SplashScreen), findsNothing);
  await _settle(t);
}

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
  await t.runAsync(() async {
    for (final e in find.byType(Image).evaluate()) {
      await precacheImage((e.widget as Image).image, e);
    }
    await Future<void>.delayed(const Duration(milliseconds: 450));
  });
  for (var i = 0; i < 5; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _write(ui.Image image, String name) async {
  final png = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  File('$_raw/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(png!.buffer.asUint8List());
}

Future<void> _save(WidgetTester t, String name) => t.runAsync(() async {
  final view = t.binding.renderViews.first;
  final b = view.paintBounds;
  await _write(
    await (view.debugLayer! as OffsetLayer).toImage(
      Rect.fromLTRB(b.left, b.top + _bar * t.view.devicePixelRatio, b.right, b.bottom),
    ),
    name,
  );
}).then((_) {});

StaffPainter _painter(WidgetTester t) => t
    .widgetList<CustomPaint>(find.byType(CustomPaint))
    .map((c) => c.painter)
    .whereType<StaffPainter>()
    .first;

/// Scrolls the header to its [label] button and taps it.
Future<void> _press(WidgetTester t, String label) async {
  await t.ensureVisible(find.text(label));
  await _settle(t);
  await t.tap(find.text(label));
}

/// Presses Play and stops the clock's frame on [step].
Future<void> _playTo(WidgetTester t, int step) async {
  await t.tap(find.text('PLAY'));
  await t.pump();
  for (var i = 0; i < 4000; i++) {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
    await t.pump(const Duration(milliseconds: 20));
    if (_painter(t).currentStep == step) return;
  }
  fail('never reached step $step');
}

void main() {
  final skip = _raw == null || _raw!.isEmpty;
  setUpAll(() async {
    if (skip) return;
    await _load('PressStart2P', 'assets/fonts/PressStart2P-Regular.ttf');
    await _load('EmojioClef', 'assets/fonts/EmojioClef.otf');
    await _load(_emoji, '$_fonts/NotoColorEmoji-sbix.ttf');
    await _load('monospace', '$_fonts/DroidSansMono.ttf');
    final root = Platform.environment['FLUTTER_ROOT'] ??
        File(Platform.resolvedExecutable).parent.parent.parent.parent.parent.path;
    await _load('MaterialIcons', '$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    await _load('Roboto', '$root/bin/cache/artifacts/material_fonts/Roboto-Regular.ttf');
    debugStaffFontFallback = const [_emoji];
  });
  setUp(rootBundle.clear);

  void shot(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) async {
        final semantics = t.ensureSemantics();
        await body(t);
        semantics.dispose();
        expect(t.takeException(), isNull);
        await _save(t, name);
        await t.pumpWidget(const SizedBox()); // stops the ticker
      }, skip: skip);

  for (final w in [_phone, _seven, _ten]) {
    final tablet = w != _phone;
    // Sheets on a phone are shot on a small one, where they fill the screen.
    final small = tablet ? w : _phoneSmall;
    final d = w.name;
    shot('$d/play', (t) async {
      await _boot(t, w, _hero);
      await _playTo(t, tablet ? 6 : 2);
    });
    shot('$d/place', (t) async {
      await _boot(t, w, _faces);
    });
    shot('$d/picker', (t) async {
      await _boot(t, small, _hero);
      await t.tap(find.bySemanticsLabel('Add a sound'));
      await _settle(t);
      await t.tap(find.text('🐾'));
      await _settle(t);
    });
    shot('$d/library', (t) async {
      await _boot(t, small, _hero);
      await _press(t, 'SONGS');
      await _settle(t);
    });
    shot('$d/export', (t) async {
      await _boot(t, small, _hero);
      await _press(t, 'EXPORT');
      await _settle(t);
    });
    shot('$d/midi', (t) async {
      await _boot(t, small, _hero);
      await _press(t, 'MIDI');
      await _settle(t);
    });
  }

  // A frame of the exported video: the same painter, size and colour as
  // _renderFrameRgba in lib/main.dart, at twice the pixels.
  testWidgets('video-frame', (t) async {
    await t.runAsync(() async {
      const size = Size(1280, 720);
      final rec = ui.PictureRecorder();
      StaffPainter(
        notes: [
          for (final (i, n) in _hero.notes.indexed)
            Note(n.emoji, n.gridX, n.gridY, ((i * 37 % 10) / 10 - 0.5) * 0.3, -1000000),
        ],
        cols: kCols,
        rows: 15,
        isPlaying: true,
        currentStep: 6,
        playheadFrac: 6.2 / kCols,
        tMs: 900,
        bgColor: const Color(0xFFFFF696),
      ).paint(Canvas(rec)..scale(2), size);
      await _write(await rec.endRecording().toImage(2560, 1440), 'video-frame');
    });
  }, skip: skip);
}
