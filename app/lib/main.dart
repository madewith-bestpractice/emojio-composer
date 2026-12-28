import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:app_links/app_links.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_quick_video_encoder/flutter_quick_video_encoder.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'export/song_exporter.dart';
import 'export/wav.dart';
import 'layout.dart';
import 'manifest.dart';
import 'midi/clock_out.dart';
import 'midi/host_time.dart';
import 'midi/midi_manager.dart';
import 'midi/midi_panel.dart';
import 'monetization/access.dart';
import 'monetization/paywall.dart';
import 'monetization/paywall_copy.dart';
import 'monetization/purchases.dart';
import 'monetization/trial.dart';
import 'picker.dart';
import 'review_prompt.dart';
import 'side_panel.dart';
import 'song.dart';
import 'song_library.dart';
import 'splash.dart';
import 'staff_painter.dart';
import 'step_clock.dart';
import 'store_demo.dart';
import 'tempo_sheet.dart';
import 'theme.dart';
import 'voice_engine.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // A phone turns freely, but never upside down. A closed iPhone Duo stands
  // upright, and a roomier window composes in landscape (iPad, the Mac and an
  // iPhone Duo's inner display ignore this).
  // Asked once here so launch doesn't rotate, then again by OrientationPolicy
  // whenever the window changes, e.g. as a Duo folds onto its outer display.
  final view = ui.PlatformDispatcher.instance.implicitView;
  if (view != null && view.devicePixelRatio > 0) {
    final size = view.physicalSize / view.devicePixelRatio;
    if (!size.isEmpty) {
      SystemChrome.setPreferredOrientations(preferredOrientationsFor(size));
    }
  }
  runApp(const EmojioApp());
}

class EmojioApp extends StatelessWidget {
  const EmojioApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Emojio',
    debugShowCheckedModeBanner: false,
    theme: emojioTheme(),
    // The iPhone Duo's fold into MediaQuery, and orientation requests that
    // follow the window as it changes.
    builder: (context, child) =>
        FoldBridge(child: OrientationPolicy(child: child!)),
    home: const HarnessPage(),
  );
}

/// The app's theme. [fontFamilyFallback] is for a render test, whose engine
/// has no system emoji font to fall back to; the app leaves it to the platform.
ThemeData emojioTheme({List<String>? fontFamilyFallback}) => ThemeData(
  useMaterial3: true,
  fontFamily: Toy.font,
  fontFamilyFallback: fontFamilyFallback,
  colorSchemeSeed: Toy.header,
  scaffoldBackgroundColor: Toy.bg,
);

const int kCols = 16;

/// What the composer runs on. The app makes the real ones; a test hands in
/// stand-ins that need no audio engine, store or device.
class ComposerServices {
  const ComposerServices({
    this.engine,
    this.library,
    this.trial,
    this.purchases,
    this.midi,
    this.song,
  });

  /// A song to open once booted, as if from a shared link.
  final SharedSong? song;
  final VoiceEngine? engine;
  final SongLibrary? library;
  final TrialManager? trial;
  final PurchaseManager? purchases;
  final MidiManager? midi;
}

class HarnessPage extends StatefulWidget {
  const HarnessPage({super.key, this.services = const ComposerServices()});
  final ComposerServices services;
  @override
  State<HarnessPage> createState() => _HarnessPageState();
}

class _HarnessPageState extends State<HarnessPage>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _engine = widget.services.engine ?? VoiceEngine();
  late final _library = widget.services.library ?? SongLibrary();
  late final _trial = widget.services.trial ?? TrialManager();
  final _reviewPrompt = ReviewPrompt();
  DateTime? _paywallAt; // last paywall shown; no rating prompt right after
  late final _purchases = widget.services.purchases ?? PurchaseManager();
  late final _midi = widget.services.midi ?? MidiManager();
  MidiClockOut?
  _clockOut; // MIDI clock master (null if the host clock is unavailable)
  final _appLinks = AppLinks();
  StreamSubscription<Uri>? _linkSub; // incoming universal/share links
  late final SongExporter _exporter = SongExporter(_engine);
  final GlobalKey _exportKey = GlobalKey(); // share-sheet origin anchor (iPad)
  final GlobalKey _shareKey = GlobalKey(); // share-sheet origin anchor (iPad)
  // Handset note-grid horizontal scroll. Drives the torn-paper edge, which only
  // shows once content has actually scrolled under the clef gutter.
  final ScrollController _handsetScroll = ScrollController();
  // Palette-strip horizontal scroll. Drives a soft shadow under the pinned
  // active swatch once the set has been swiped.
  final ScrollController _paletteScroll = ScrollController();
  // The phone staff, kept through a turn: its scroll, and a note in hand.
  final GlobalKey _phoneStaffKey = GlobalKey();
  double? _staffStepX; // the phone staff's column width at the last layout
  // Sideways: the More panel, the stickers' keys (so a chosen one can be
  // scrolled into view) and where the pitch choices point.
  bool _moreOpen = false;
  final List<GlobalKey> _stickerKeys = [];
  final LayerLink _pitchLink = LayerLink();
  String? _shownSticker;
  static const int _exportLoops = 4;
  // Header button size tiers: medium labelled pills vs small icon-only chips.
  final _rng = math.Random();
  final _sw = Stopwatch();
  late final Ticker _ticker;
  final ValueNotifier<int> _repaint = ValueNotifier<int>(
    0,
  ); // drives only the staff CustomPaint
  int _midiDevices =
      0; // tracked so device connect/disconnect rebuilds the page
  int _cursorStep = 0; // MIDI shuttle scrub position (shown when stopped)
  // The scrub cursor only shows once a MIDI controller has moved it: without
  // one it's a stray wash beside the gutter.
  bool _shuttled = false;
  int _extClock = 0; // MIDI-clock pulse counter (6 per 16th step)

  /// Premium with the lifetime unlock, or during the first-days reverse trial;
  /// the free tier otherwise. Read fresh each time, so the trial lapsing or a
  /// purchase landing takes effect on the next tap.
  Access get _access => Access(premium: _purchases.unlocked || _trial.active);

  /// True if [f] is available — otherwise opens the paywall naming it and
  /// resolves true only if the user unlocks there.
  Future<bool> _requirePremium(PremiumFeature f) async {
    if (_access.allows(f)) return true;
    if (_playing) _togglePlay();
    _paywallAt = DateTime.now();
    return presentEmojioPaywall(context, _purchases, reason: f);
  }

  /// A song saved, exported, shared or listened to all the way through: maybe
  /// ask for a store rating (see ReviewPrompt for the rules).
  void _noteSuccess() => _reviewPrompt.noteSuccess(paywallAt: _paywallAt);

  /// Play/Stop pressed by the player (button or MIDI). A Stop after a full
  /// listen of a real song counts as a win; the app's own stops (before a
  /// dialog, the paywall, an export) go through [_togglePlay] and never do.
  void _playStopPressed() {
    final finishedListen =
        _playing &&
        !_midi.externalSync &&
        ReviewPrompt.playedThrough(
          noteCount: _notes.length,
          stepsPlayed: _transport.stepsPlayed,
          stepsPerLoop: kCols,
        );
    _togglePlay();
    if (finishedListen) _noteSuccess();
  }

  VoiceManifest? _manifest;
  String? _bootError;
  List<String> _palette = [];
  Set<String> _playable = {};
  String _selected = '🐶';
  int _selectedPitchOffset = 0; // -1 flat, 0 natural, +1 sharp
  bool _pitchPickerOpen = false;
  bool _pitchManuallySet = false;

  final List<Note> _notes = [];
  final List<List<Note>> _undoStack = [];
  static const int _maxUndo = 50;
  double _bpm = 110;
  bool _playing = false;
  int _currentStep = -1;
  double _playheadFrac = 0;
  late final _transport = StepClock(cols: kCols, bpm: _bpm, swing: _swing);
  (int, int)? _lastPainted;
  double _lastPressure =
      1.0; // latest Apple Pencil pressure (1.0 for finger/mouse)

  // Swing (delays every other 16th for a groovy feel) is fixed off — the header
  // toggle was removed. Transport and export still route through _swing.
  static const double _swing = 0.0;

  String? _currentId;
  String _currentName = 'Untitled';

  int get _rows => _manifest?.scale.length ?? 15;
  int get _nowMs => _sw.elapsedMilliseconds;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ticker = createTicker(_onTick);
    _sw.start();
    // MIDI clock master; null if the Mach host clock can't be resolved (non-Apple
    // platform) so the rest of the app is unaffected.
    try {
      _clockOut = MidiClockOut(
        clock: MachHostClock(),
        send: (bytes, ts) => _midi.sendRealtime(bytes, timestamp: ts),
      );
    } catch (e) {
      debugPrint('clock-out unavailable: $e');
    }
    _boot();
  }

  /// Leaving the app on a phone or tablet stops the song: no frames come while
  /// it's away, so it couldn't keep playing anyway.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused && _playing) _stopTransport();
  }

  Future<void> _boot() async {
    try {
      // Music-app audio session: plays through the silent/ringer switch; stop
      // cleanly on interruptions (calls/Siri) and when headphones are unplugged.
      // Playback does not survive backgrounding or screen-lock: the transport is
      // driven by a Ticker, and iOS stops delivering frames. Guarded so
      // unsupported platforms don't break boot.
      try {
        final session = await AudioSession.instance;
        await session.configure(const AudioSessionConfiguration.music());
        session.interruptionEventStream.listen((e) {
          if (e.begin && _playing && mounted) _stopTransport();
        });
        session.becomingNoisyEventStream.listen((_) {
          if (_playing && mounted) _stopTransport();
        });
        await session.setActive(true);
      } catch (e) {
        debugPrint('audio session config failed: $e');
      }
      await _trial.ensureStarted(); // never throws
      _purchases.addListener(_onMonetizationChange);
      await _purchases.init();
      // MIDI is Premium: without it, incoming events are ignored.
      _midi.onNote = (e) {
        if (_midiOn) _onMidiNote(e);
      };
      _midi.onAction = (a) {
        if (_midiOn) _doMidiAction(a);
      };
      _midi.onShuttle = (d) {
        if (_midiOn) _shuttle(d);
      };
      _midi.onPaletteSlot = (i) {
        if (_midiOn) _selectSlot(i);
      };
      _midi.onClock = () {
        if (_midiOn) _extClockStep();
      };
      _midi.onStart = () {
        if (_midiOn) _extStart();
      };
      _midi.onContinue = () {
        if (_midiOn && _midi.externalSync) setState(() => _playing = true);
      };
      _midi.onStop = () {
        if (_midiOn) _extStop();
      };
      _midi.onSongPosition = (b) {
        if (_midiOn) _extSongPos(b);
      };
      await _midi.init();
      _midiDevices = _midi.devices.length;
      _midi.addListener(_onMidiDevices);
      final m = await VoiceManifest.load();
      await _engine.init(m);
      final playable = m.playableEmojis();
      // Free users start with sounds they can pick themselves.
      final starters = playable.where(_access.canUseVoice).toList();
      final shuffled = List.of(starters.isEmpty ? playable : starters)
        ..shuffle(_rng);
      setState(() {
        _manifest = m;
        _playable = playable.toSet();
        _palette = shuffled.take(6).toList();
        if (_palette.isNotEmpty) _selected = _palette.first;
      });
      _ticker.start();
      final song = widget.services.song;
      if (song != null) _loadShared(song);
      _initDeepLinks();
      await loadStoreDemo();
      final demo = storeDemo;
      if (demo != null) {
        await _runStoreDemo(demo);
      } else {
        await _explainTrialEnd();
      }
    } catch (e, st) {
      debugPrint('boot failed: $e\n$st');
      setState(() => _bootError = '$e');
    }
  }

  /// Says once, on the first launch after the trial, what changed and what
  /// stays free. Waits for a launch where the store has said Premium isn't
  /// owned, so a buyer is never told their days are over.
  Future<void> _explainTrialEnd() async {
    if (_purchases.unlocked) {
      await _trial.settleEndNote();
    } else if (_trial.active) {
      await _trial.oweEndNote();
    } else if (_purchases.customerKnown &&
        await _trial.endNoteDue() &&
        await _trial.settleEndNote() &&
        mounted) {
      if (await presentTrialOver(context) && mounted) _openPaywall();
    }
  }

  void _onMonetizationChange() {
    if (mounted) setState(() {});
  }

  // Rebuild the page only when the MIDI device list changes (not per note),
  // so the 🎹 button appears/disappears without per-frame page rebuilds.
  void _onMidiDevices() {
    if (mounted && _midi.devices.length != _midiDevices) {
      setState(() => _midiDevices = _midi.devices.length);
    }
    // Also picks up the clock-master / follow-clock toggles flipping mid-play.
    _syncClockOut();
  }

  bool get _midiOn => _access.allows(PremiumFeature.midi);

  bool get _clockOutShouldRun =>
      _playing && _midiOn && _midi.sendClock && !_midi.externalSync;

  // Start/stop the clock master to match the transport + settings. Anchored at
  // the same play-press instant as _transport, so the app's audio and the
  // emitted 24-PPQN clock share a downbeat (same host clock, same rate).
  void _syncClockOut() {
    final co = _clockOut;
    if (co == null) return;
    if (_clockOutShouldRun && !co.isRunning) {
      co.start(_bpm);
    } else if (!_clockOutShouldRun && co.isRunning) {
      co.stop();
    }
  }

  // ---- transport ----
  void _onTick(Duration _) {
    // Internal clock. When synced to external MIDI clock, the clock handlers
    // drive the step instead (see _extClockStep).
    if (_playing && !_midi.externalSync) {
      final now = _nowMs;
      // Every step whose (swung) onset has passed, so a laggy frame never drops
      // notes.
      for (final step in _transport.takeDue(now)) {
        _currentStep = step;
        _playStep(step);
      }
      // Smooth straight sweep for the playhead (swing is an audio-timing detail).
      _playheadFrac = _transport.playhead(now);
    }
    // Repaint ONLY the staff, and only while something is animating — no
    // whole-page rebuild per frame, and fully idle (0 render CPU) when static.
    final now = _nowMs;
    final animating = _playing || _notes.any((n) => now - n.createdAtMs < 360);
    if (animating) _repaint.value++;
  }

  void _playStep(int step) {
    for (final n in _notes) {
      if (n.gridX != step) continue;
      _engine.playEmoji(
        n.emoji,
        n.gridY,
        velocity: n.velocity,
        pitchOffset: n.pitchOffset,
      );
      if (_midi.outEnabled && _midiOn && _manifest != null) {
        final ev = _manifest!.emojiVoices[n.emoji];
        _midi.sendNote(
          _engine.midiForRow(n.gridY) + (ev?.semi ?? 0) + n.pitchOffset,
        );
      }
    }
  }

  // ---- MIDI input handlers ----
  void _onMidiNote(MidiEvent e) {
    if (_manifest == null || !e.isNoteOn) return;
    if (_midi.channelFilter != -1 && e.channel != _midi.channelFilter) return;
    final ev = _manifest!.emojiVoices[_selected];
    if (ev == null) return;
    final note = (e.data1 + 12 * _midi.octaveShift).clamp(0, 127).toInt();
    final vel = _midi.useVelocity
        ? (e.data2 / 127).clamp(0.15, 1.0).toDouble()
        : 1.0;
    if (_midi.livePlay) {
      _engine.playSynth(
        ev.synth,
        note,
        velocity: vel,
        pan: _engine.panForEmoji(_selected),
      );
    }
    if (_midi.recordArm && _playing && _currentStep >= 0) {
      final (gy, pitchOffset) = _placementForMidi(note, ev.semi);
      final idx = _notes.indexWhere(
        (n) => n.gridX == _currentStep && n.gridY == gy,
      );
      _snapshotForUndo();
      setState(() {
        if (idx >= 0) {
          _notes[idx]
            ..pitchOffset = pitchOffset
            ..pitchEdited = pitchOffset != 0
            ..createdAtMs = _nowMs;
        } else {
          _notes.add(
            Note(
              _selected,
              _currentStep,
              gy,
              (_rng.nextDouble() - 0.5) * 0.3,
              _nowMs,
              velocity: vel,
              pitchOffset: pitchOffset,
              pitchEdited: pitchOffset != 0,
            ),
          );
        }
      });
    }
  }

  void _doMidiAction(MidiAction a) {
    switch (a) {
      case MidiAction.playStop:
        _playStopPressed();
      case MidiAction.clear:
        _snapshotForUndo();
        setState(_notes.clear);
      case MidiAction.prevVoice:
        _cycleVoice(-1);
      case MidiAction.nextVoice:
        _cycleVoice(1);
      case MidiAction.octaveDown:
        _midi.setOctaveShift(_midi.octaveShift - 1);
      case MidiAction.octaveUp:
        _midi.setOctaveShift(_midi.octaveShift + 1);
      case MidiAction.shuttle:
        break; // via onShuttle
    }
  }

  void _selectSlot(int i) {
    if (i >= 0 && i < _palette.length) _select(_palette[i]);
  }

  // ---- external MIDI-clock transport ----
  // Steps only mutate fields (the ticker repaints the staff); start and stop
  // rebuild the page, so the Play button and playhead follow the other device.
  void _extClockStep() {
    if (!_midi.externalSync || !_playing) return;
    if (++_extClock >= 6) {
      _extClock = 0;
      final ns = (_currentStep + 1) % kCols;
      _currentStep = ns;
      _playheadFrac = ns / kCols;
      _playStep(ns);
    }
  }

  void _extStart() {
    if (!_midi.externalSync) return;
    setState(() {
      _playing = true;
      _extClock = 0;
      _currentStep = 0;
      _playheadFrac = 0;
    });
    _playStep(0);
  }

  void _extStop() {
    if (!_midi.externalSync) return;
    setState(() {
      _playing = false;
      _currentStep = -1;
    });
  }

  void _extSongPos(int beats) {
    if (!_midi.externalSync) return;
    _currentStep = beats % kCols;
    _extClock = 0;
    _playheadFrac = _currentStep / kCols;
  }

  void _cycleVoice(int dir) {
    if (_palette.isEmpty) return;
    final i = _palette.indexOf(_selected);
    final idx =
        (((i < 0 ? 0 : i) + dir) % _palette.length + _palette.length) %
        _palette.length;
    _select(_palette[idx]);
  }

  void _shuttle(int delta) {
    setState(() {
      _shuttled = true;
      _cursorStep = ((_cursorStep + delta) % kCols + kCols) % kCols;
    });
    for (final n in _notes) {
      if (n.gridX == _cursorStep) {
        _engine.playEmoji(
          n.emoji,
          n.gridY,
          velocity: n.velocity,
          pitchOffset: n.pitchOffset,
        );
      }
    }
  }

  static const _pcNames = [
    'C',
    'C#',
    'D',
    'D#',
    'E',
    'F',
    'F#',
    'G',
    'G#',
    'A',
    'A#',
    'B',
  ];
  String _pcName(int midi) => _pcNames[midi % 12];

  (int, int) _placementForMidi(int note, int semi) {
    final target = note - semi;
    var bestRow = 0, bestOffset = 0, bestD = 1 << 30;
    for (var i = 0; i < _rows; i++) {
      final base = _engine.midiForRow(i);
      for (var offset = -1; offset <= 1; offset++) {
        final dd = (base + offset - target).abs();
        if (dd < bestD) {
          bestD = dd;
          bestRow = i;
          bestOffset = offset;
        }
      }
    }
    return (bestRow, bestOffset);
  }

  Future<void> _openMidi() async {
    if (!await _requirePremium(PremiumFeature.midi) || !mounted) return;
    if (ComposerLayout.of(context).sideways) {
      await showSidePanel<void>(
        context,
        title: '🎹 MIDI',
        builder: (_) =>
            MidiPanel(midi: _midi, palette: _palette, titled: false),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchor(context),
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => FractionallySizedBox(
        heightFactor: 0.88,
        child: MidiPanel(midi: _midi, palette: _palette),
      ),
    );
  }

  // ---- export ----
  Future<void> _openExport() async {
    if (_playing) _togglePlay();
    if (ComposerLayout.of(context).sideways) {
      await showSidePanel<void>(
        context,
        title: 'EXPORT',
        color: Toy.purple,
        titleColor: Colors.white,
        background: Toy.bg,
        builder: (ctx) => Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: _exportBody(ctx, titled: false),
          ),
        ),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchor(context),
      // Sized to its content: on half of an open iPhone Duo the default cap
      // (9/16 of the half) is shorter than the two export buttons.
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 36),
        child: SingleChildScrollView(child: _exportBody(ctx)),
      ),
    );
  }

  Widget _exportBody(BuildContext ctx, {bool titled = true}) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (titled) ...[
        Text('EXPORT', style: Toy.label(11)),
        const SizedBox(height: 6),
      ],
      Text(
        '~$_exportLoops loops of your song',
        style: const TextStyle(fontSize: 11, color: Colors.black54),
      ),
      const SizedBox(height: 18),
      ToyButton(
        label: 'Audio (WAV)',
        emoji: '🎵',
        color: Toy.green,
        fontSize: 11,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        onPressed: () {
          Navigator.pop(ctx);
          _exportAudio();
        },
      ),
      const SizedBox(height: 12),
      ToyButton(
        label: 'Video (MP4)',
        emoji: '🎬',
        color: Toy.accent,
        fontSize: 11,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        locked: !_access.allows(PremiumFeature.videoExport),
        onPressed: () async {
          Navigator.pop(ctx);
          if (await _requirePremium(PremiumFeature.videoExport)) {
            _exportVideo();
          }
        },
      ),
      const SizedBox(height: 10),
      const Text(
        'Video shows just your song, without the buttons.',
        style: TextStyle(fontSize: 10, color: Colors.black45),
      ),
    ],
  );

  String _exportName() {
    final base = _currentName == 'Untitled' ? 'emojio-song' : _currentName;
    final clean = base
        .replaceAll(RegExp(r'[^A-Za-z0-9 _-]'), '')
        .trim()
        .replaceAll(' ', '_');
    return clean.isEmpty ? 'emojio-song' : clean;
  }

  void _showProgress(String msg) => showDialog<void>(
    context: context,
    anchorPoint: foldAnchor(context),
    barrierDismissible: false,
    builder: (_) => AlertDialog(
      content: Row(
        children: [
          const SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 16),
          Expanded(child: Text(msg, style: const TextStyle(fontSize: 13))),
        ],
      ),
    ),
  );

  void _dismissProgress() {
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
  }

  void _snack(String m, {Duration duration = const Duration(seconds: 4)}) {
    if (!mounted) return;
    // On a phone's side a full-width bar would cover the lowest rows and the
    // add button; a short one floats over the music.
    final sideways = ComposerLayout.of(context).sideways;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(m),
        duration: duration,
        behavior: sideways ? SnackBarBehavior.floating : null,
        width: sideways ? 380 : null,
      ),
    );
  }

  /// Opens the share sheet; false if the user closed it without sharing.
  Future<bool> _shareFile(String path, String mime) async {
    final box = _exportKey.currentContext?.findRenderObject() as RenderBox?;
    final origin = box != null
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(path, mimeType: mime)],
        sharePositionOrigin: origin,
      ),
    );
    return result.status != ShareResultStatus.dismissed;
  }

  // Render ~[_exportLoops] loops of the song to a shareable WAV in a temp file.
  Future<File> _renderWav() async {
    final r = await _exporter.renderAudio(
      notes: _notes,
      bpm: _bpm,
      swing: _swing,
      cols: kCols,
      loops: _exportLoops,
    );
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/${_exportName()}.wav');
    await file.writeAsBytes(encodeWav(r.stereo, sampleRate: r.sampleRate));
    return file;
  }

  Future<void> _exportAudio() async {
    if (_notes.isEmpty) {
      _snack('Add some notes first!');
      return;
    }
    _showProgress('Rendering audio…');
    try {
      final file = await _renderWav();
      _dismissProgress();
      if (await _shareFile(file.path, 'audio/wav')) _noteSuccess();
    } catch (e, st) {
      debugPrint('audio export failed: $e\n$st');
      _dismissProgress();
      _snack('Export failed: $e');
    }
  }

  // Share the song straight to the iOS share sheet: a link that opens/plays/
  // remixes it in the web player, plus the rendered audio as an attachment.
  Future<void> _shareSong() async {
    if (_notes.isEmpty) {
      _snack('Add some notes first!');
      return;
    }
    if (_playing) _togglePlay();
    _showProgress('Getting your song ready…');
    try {
      final file = await _renderWav();
      final url = webShareUrl(
        bpm: _bpm,
        palette: _palette,
        notes: _notes
            .map(
              (n) => SongNote(
                n.emoji,
                n.gridX,
                n.gridY,
                velocity: n.velocity,
                pitchOffset: n.pitchOffset,
                pitchEdited: n.pitchEdited,
              ),
            )
            .toList(),
      );
      _dismissProgress();
      final box = _shareKey.currentContext?.findRenderObject() as RenderBox?;
      final origin = box != null
          ? box.localToGlobal(Offset.zero) & box.size
          : null;
      final result = await SharePlus.instance.share(
        ShareParams(
          text: '🎵 Check out my Emojio song!\n$url',
          files: [XFile(file.path, mimeType: 'audio/wav')],
          sharePositionOrigin: origin,
        ),
      );
      if (result.status != ShareResultStatus.dismissed) _noteSuccess();
    } catch (e, st) {
      debugPrint('share failed: $e\n$st');
      _dismissProgress();
      _snack('Share failed: $e');
    }
  }

  Future<void> _exportVideo() async {
    if (_notes.isEmpty) {
      _snack('Add some notes first!');
      return;
    }
    _showProgress('Rendering video…');
    try {
      final r = await _exporter.renderAudio(
        notes: _notes,
        bpm: _bpm,
        swing: _swing,
        cols: kCols,
        loops: _exportLoops,
      );
      const fps = 30, width = 1280, height = 720;
      final frameCount = (r.durationSec * fps).round();
      final stepMs = 60000 / _bpm / 4;
      final barMs = kCols * stepMs;
      // Static note copies (no stamp-in animation during export).
      final frameNotes = _notes
          .map(
            (n) => Note(
              n.emoji,
              n.gridX,
              n.gridY,
              n.rotation,
              -1000000,
              velocity: n.velocity,
              pitchOffset: n.pitchOffset,
              pitchEdited: n.pitchEdited,
            ),
          )
          .toList();
      final labels = _engine.scaleMode == ScaleMode.free
          ? null
          : List.generate(_rows, (i) => _pcName(_engine.midiForRow(i)));
      final showClef = _engine.scaleMode == ScaleMode.free;

      final dir = await getTemporaryDirectory();
      final path = '${dir.path}/${_exportName()}.mp4';
      await FlutterQuickVideoEncoder.setup(
        width: width,
        height: height,
        fps: fps,
        videoBitrate: 4000000,
        profileLevel: ProfileLevel.highAutoLevel,
        audioChannels: 2,
        audioBitrate: 128000,
        sampleRate: r.sampleRate,
        filepath: path,
      );

      final samplesPerFrame =
          (r.sampleRate / fps).round() * 2; // interleaved stereo
      var audioPos = 0;
      for (var f = 0; f < frameCount; f++) {
        final elapsedMs = f / fps * 1000;
        final rgba = await _renderFrameRgba(
          width,
          height,
          currentStep: (elapsedMs / stepMs).floor() % kCols,
          playheadFrac: (elapsedMs % barMs) / barMs,
          tMs: elapsedMs.round(),
          notes: frameNotes,
          rowLabels: labels,
          showClef: showClef,
        );
        await FlutterQuickVideoEncoder.appendVideoFrame(rgba);
        final end = math.min(audioPos + samplesPerFrame, r.stereo.length);
        if (end > audioPos) {
          await FlutterQuickVideoEncoder.appendAudioFrame(
            pcm16Bytes(Float32List.sublistView(r.stereo, audioPos, end)),
          );
          audioPos = end;
        }
      }
      if (audioPos < r.stereo.length) {
        await FlutterQuickVideoEncoder.appendAudioFrame(
          pcm16Bytes(Float32List.sublistView(r.stereo, audioPos)),
        );
      }
      await FlutterQuickVideoEncoder.finish();
      _dismissProgress();
      if (await _shareFile(path, 'video/mp4')) _noteSuccess();
    } catch (e, st) {
      debugPrint('video export failed: $e\n$st');
      _dismissProgress();
      _snack('Video export failed: $e');
    }
  }

  Future<Uint8List> _renderFrameRgba(
    int width,
    int height, {
    required int currentStep,
    required double playheadFrac,
    required int tMs,
    required List<Note> notes,
    List<String>? rowLabels,
    required bool showClef,
  }) async {
    final recorder = ui.PictureRecorder();
    StaffPainter(
      notes: notes,
      cols: kCols,
      rows: _rows,
      isPlaying: true,
      currentStep: currentStep,
      playheadFrac: playheadFrac,
      tMs: tMs,
      rowLabels: rowLabels,
      showClef: showClef,
      bgColor: const Color(0xFFFFF696), // brand yellow
    ).paint(Canvas(recorder), Size(width.toDouble(), height.toDouble()));
    final img = await recorder.endRecording().toImage(width, height);
    final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();
    return bd!.buffer.asUint8List();
  }

  void _togglePlay() {
    setState(() {
      _playing = !_playing;
      _currentStep = -1;
      if (_playing) {
        _transport.start(_nowMs);
      }
    });
    _syncClockOut();
  }

  void _stopTransport() {
    setState(() {
      _playing = false;
      _currentStep = -1;
    });
    _syncClockOut();
  }

  // ---- editing ----
  void _toggleAt(
    Offset p,
    Size size, {
    StaffSpec spec = const StaffSpec(),
    Offset? globalPosition,
  }) {
    final pitchNote = _pitchBadgeNoteAt(p, size, spec: spec);
    if (pitchNote != null) {
      _openNotePitchMenu(pitchNote, globalPosition);
      return;
    }

    final hit = spec.metrics(size, kCols, _rows).hitTest(p);
    if (hit == null) return;
    final (gx, gy) = hit;
    final idx = _notes.indexWhere((n) => n.gridX == gx && n.gridY == gy);
    if (idx < 0) {
      _snapshotForUndo();
      setState(() => _addNote(gx, gy));
      return;
    }
    final n = _notes[idx];
    final retune =
        _pitchManuallySet &&
        (n.pitchOffset != _selectedPitchOffset || !n.pitchEdited);
    if (!retune) {
      _snapshotForUndo();
      setState(() => _notes.removeAt(idx));
      return;
    }
    _snapshotForUndo();
    setState(() {
      n
        ..pitchOffset = _selectedPitchOffset
        ..pitchEdited = true
        ..createdAtMs = _nowMs;
    });
    HapticFeedback.selectionClick();
    _engine.playEmoji(
      n.emoji,
      n.gridY,
      velocity: n.velocity,
      pitchOffset: n.pitchOffset,
    );
  }

  Note? _pitchBadgeNoteAt(
    Offset p,
    Size size, {
    StaffSpec spec = const StaffSpec(),
  }) {
    final m = spec.metrics(size, kCols, _rows);
    final noteSize = m.noteSize;
    final radius = (noteSize * 0.23).clamp(8.0, 15.0).toDouble();
    for (final n in _notes.reversed) {
      if (!n.pitchEdited) continue;
      final c = m.cellCenter(n.gridX, n.gridY);
      final badgeCenter = c + Offset(noteSize * 0.45, -noteSize * 0.45);
      if ((p - badgeCenter).distance <= radius + 8) return n;
    }
    return null;
  }

  Future<void> _openNotePitchMenu(Note n, Offset? globalPosition) async {
    HapticFeedback.selectionClick();
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    final global = globalPosition ?? Offset.zero;
    final position = overlay == null
        ? const RelativeRect.fromLTRB(0, 0, 0, 0)
        : RelativeRect.fromRect(
            Rect.fromCenter(center: global, width: 1, height: 1),
            Offset.zero & overlay.size,
          );
    final picked = await showMenu<int>(
      context: context,
      position: position,
      items: [
        for (final offset in const [-1, 0, 1])
          PopupMenuItem<int>(
            value: offset,
            child: Center(
              child: Text(_pitchSymbol(offset), style: Toy.label(12)),
            ),
          ),
      ],
    );
    if (picked == null || !mounted) return;
    if (picked != n.pitchOffset) _snapshotForUndo();
    setState(() {
      n
        ..pitchOffset = picked
        ..pitchEdited = true
        ..createdAtMs = _nowMs;
    });
    _engine.playEmoji(
      n.emoji,
      n.gridY,
      velocity: n.velocity,
      pitchOffset: n.pitchOffset,
    );
  }

  // ---- drag a placed note to a new cell (long-press to grab) ----
  Note? _dragNote;
  // Whether this drag or paint run has saved an undo step yet. Saved at the
  // first change, so a gesture that changes nothing leaves nothing to undo.
  bool _gestureSaved = false;

  void _saveGestureOnce() {
    if (_gestureSaved) return;
    _gestureSaved = true;
    _snapshotForUndo();
  }

  void _grabAt(Offset p, Size size, {StaffSpec spec = const StaffSpec()}) {
    _dragNote = null; // a hold cut short left nothing in hand
    final hit = spec.metrics(size, kCols, _rows).hitTest(p);
    if (hit == null) return;
    final (gx, gy) = hit;
    final idx = _notes.indexWhere((n) => n.gridX == gx && n.gridY == gy);
    if (idx < 0) return; // long-pressed empty space — nothing to grab
    _gestureSaved = false;
    HapticFeedback.mediumImpact(); // "picked up"
    setState(() => _dragNote = _notes[idx]);
  }

  void _dragTo(Offset p, Size size, {StaffSpec spec = const StaffSpec()}) {
    final n = _dragNote;
    if (n == null) return;
    final hit = spec.metrics(size, kCols, _rows).hitTest(p);
    if (hit == null) return;
    final (gx, gy) = hit;
    if (n.gridX == gx && n.gridY == gy) return;
    // Don't stack onto a cell another note already holds.
    if (_notes.any((o) => !identical(o, n) && o.gridX == gx && o.gridY == gy)) {
      return;
    }
    _saveGestureOnce();
    setState(() {
      n
        ..gridX = gx
        ..gridY = gy;
    });
  }

  void _dropNote() {
    if (_dragNote == null) return;
    HapticFeedback.selectionClick(); // "dropped"
    setState(() => _dragNote = null);
  }

  void _paintAt(Offset p, Size size, {StaffSpec spec = const StaffSpec()}) {
    final hit = spec.metrics(size, kCols, _rows).hitTest(p);
    if (hit == null || hit == _lastPainted) return;
    _lastPainted = hit;
    final (gx, gy) = hit;
    if (_notes.any((n) => n.gridX == gx && n.gridY == gy)) return;
    _saveGestureOnce();
    setState(() => _addNote(gx, gy));
  }

  void _addNote(int gx, int gy) {
    // Apple Pencil pressure -> velocity (kept above ~0.45 so light taps aren't silent).
    final v = (0.45 + 0.55 * _lastPressure).clamp(0.0, 1.0);
    _notes.add(
      Note(
        _selected,
        gx,
        gy,
        (_rng.nextDouble() - 0.5) * 0.3,
        _nowMs,
        velocity: v,
        pitchOffset: _selectedPitchOffset,
        pitchEdited: _pitchManuallySet,
      ),
    );
    _engine.playEmoji(
      _selected,
      gy,
      velocity: v,
      pitchOffset: _selectedPitchOffset,
    );
  }

  void _snapshotForUndo() {
    _undoStack.add(
      _notes
          .map(
            (n) => Note(
              n.emoji,
              n.gridX,
              n.gridY,
              n.rotation,
              n.createdAtMs,
              velocity: n.velocity,
              pitchOffset: n.pitchOffset,
              pitchEdited: n.pitchEdited,
            ),
          )
          .toList(),
    );
    if (_undoStack.length > _maxUndo) _undoStack.removeAt(0);
  }

  void _undo() {
    if (_undoStack.isEmpty) return;
    setState(() {
      _notes
        ..clear()
        ..addAll(_undoStack.removeLast());
    });
  }

  void _randomize() {
    if (_palette.isEmpty) return;
    _snapshotForUndo();
    setState(() {
      _notes.clear();
      const preferred = [0, 4, 8, 12];
      final count = 12 + _rng.nextInt(8);
      for (var i = 0; i < count; i++) {
        final gx = _rng.nextDouble() < 0.6
            ? preferred[_rng.nextInt(preferred.length)]
            : _rng.nextInt(kCols);
        final gy = _rng.nextInt(_rows);
        if (_notes.any((n) => n.gridX == gx && n.gridY == gy)) continue;
        _notes.add(
          Note(
            _palette[_rng.nextInt(_palette.length)],
            gx,
            gy,
            (_rng.nextDouble() - 0.5) * 0.3,
            _nowMs,
          ),
        );
      }
    });
  }

  // ---- palette ----
  void _select(String e) {
    setState(() => _selected = e);
    _engine.playEmoji(e, 7, pitchOffset: _selectedPitchOffset);
  }

  void _addToPalette(String c) {
    setState(() {
      _palette.remove(c);
      if (_palette.length >= 10) _palette.removeAt(0);
      _palette.add(c);
      _selected = c;
    });
    _engine.playEmoji(c, 7, pitchOffset: _selectedPitchOffset);
  }

  Future<void> _openPicker() async {
    final picked = await showEmojiPicker(
      context,
      playable: _playable,
      locked: _access.lockedAmong(_playable),
      // Hear the sticker when it's chosen (or hovered with Apple Pencil), at a
      // middle pitch.
      onPreview: (e) =>
          _engine.playEmoji(e, _rows ~/ 2, pitchOffset: _selectedPitchOffset),
    );
    if (picked == null || !mounted) return;
    // A locked sticker still previews in the picker; choosing one offers
    // Premium, and adds it straight away if the user unlocks there.
    if (!_access.canUseVoice(picked) &&
        !await _requirePremium(PremiumFeature.voices)) {
      return;
    }
    _addToPalette(picked);
  }

  // ---- library ----
  void _newSong() {
    _snapshotForUndo();
    setState(() {
      _currentId = null;
      _currentName = 'Untitled';
      _notes.clear();
    });
  }

  // Playful song-name words paired with the emoji voices below.
  static const List<String> _songWords = [
    'Jam',
    'Tune',
    'Groove',
    'Beat',
    'Bop',
    'Anthem',
    'Riff',
    'Melody',
    'Ditty',
    'Jingle',
    'Remix',
    'Medley',
    'Loop',
    'Number',
  ];

  // A fun default name built from two of the song's emoji voices (lion, rocket,
  // unicorn, ...) plus a synonym for "song" — e.g. "Lion Rocket Jam".
  String _suggestSongName() {
    String cap(String s) =>
        s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';
    final source = _notes.isNotEmpty ? _notes.map((n) => n.emoji) : _palette;
    final words = <String>[];
    for (final e in source) {
      final syn = _manifest?.emojiVoices[e]?.synth;
      if (syn != null && !words.contains(syn)) words.add(syn);
    }
    words.shuffle(_rng);
    final picks = words.take(2).map(cap).toList();
    final song = _songWords[_rng.nextInt(_songWords.length)];
    return picks.isEmpty ? song : '${picks.join(' ')} $song';
  }

  Future<void> _saveFlow() async {
    // An empty song isn't worth one of the free saves.
    if (_notes.isEmpty) {
      _snack('Add some notes first!');
      return;
    }
    // Stop the transport first (like Library/Export/MIDI do) so the naming
    // dialog + keyboard don't compete with live playback for the CPU — that
    // contention was starving the audio thread (crackle/drop-outs).
    if (_playing) _togglePlay();
    // Free keeps a few songs. Songs already saved past the limit (e.g. during
    // the trial) are never touched — only a new save asks for Premium.
    final saved = (await _library.list()).length;
    if (!mounted) return;
    if (!_access.canSaveAnother(saved) &&
        !await _requirePremium(PremiumFeature.unlimitedSongs)) {
      return;
    }
    if (!mounted) return;
    // Every save writes a NEW song file rather than overwriting the last one,
    // pre-filled with a generated name the user can keep or edit.
    final name = await _promptName(initial: _suggestSongName());
    if (name == null) return;
    final notes = _notes
        .map(
          (n) => SongNote(
            n.emoji,
            n.gridX,
            n.gridY,
            velocity: n.velocity,
            pitchOffset: n.pitchOffset,
            pitchEdited: n.pitchEdited,
          ),
        )
        .toList();
    final s = Song.fresh(
      name: name,
      bpm: _bpm,
      palette: _palette,
      selectedEmoji: _selected,
    )..notes = notes;
    try {
      await _library.save(s);
    } catch (e) {
      debugPrint('save failed: $e');
      _snack("That song didn't save. Is your device out of space?");
      return;
    }
    if (!mounted) return;
    setState(() {
      _currentId = s.id;
      _currentName = name;
    });
    _snack('Saved "$name"', duration: const Duration(seconds: 1));
    _noteSuccess();
  }

  Future<String?> _promptName({required String initial}) => showDialog<String>(
    context: context,
    anchorPoint: foldAnchor(context),
    barrierDismissible:
        false, // must use Cancel/Save — avoids stray-tap dismissal
    builder: (ctx) => _NameDialog(initial: initial),
  );

  void _loadSong(Song s) => setState(() {
    if (_notes.isNotEmpty) _snapshotForUndo(); // an unsaved song isn't lost
    _currentId = s.id;
    _currentName = s.name;
    _applyBpm(s.bpm.clamp(60, 180));
    if (s.palette.isNotEmpty) _palette = s.palette;
    _selected =
        s.selectedEmoji ?? (_palette.isNotEmpty ? _palette.first : _selected);
    _notes
      ..clear()
      ..addAll(
        s.notes
            .where(
              (n) =>
                  n.gridX >= 0 &&
                  n.gridX < kCols &&
                  n.gridY >= 0 &&
                  n.gridY < _rows,
            )
            .map(
              (n) => Note(
                n.emoji,
                n.gridX,
                n.gridY,
                (_rng.nextDouble() - 0.5) * 0.3,
                _nowMs,
                velocity: n.velocity,
                pitchOffset: n.pitchOffset,
                pitchEdited: n.pitchEdited,
              ),
            ),
      );
  });

  // ---- deep links ----
  // A shared link (universal link, or one pasted/opened) that carries a song in
  // its `#s=` payload opens it here — on cold start and while already running.
  // The stream replays the link that launched the app, so that's all it takes;
  // asking for the initial link as well loaded it twice.
  void _initDeepLinks() {
    try {
      _linkSub = _appLinks.uriLinkStream.listen(_handleIncomingLink);
    } catch (e) {
      debugPrint('deep link init failed: $e');
    }
  }

  void _handleIncomingLink(Uri uri) {
    final shared = sharedSongFromUri(uri);
    if (shared == null || !mounted) return;
    final replaced = _notes.isNotEmpty;
    _loadShared(shared);
    _snack(
      replaced
          ? 'Loaded shared song! Tap Undo to get your notes back.'
          : 'Loaded shared song!',
    );
  }

  /// Debug builds only: sets up one store screenshot (see store_demo.dart).
  Future<void> _runStoreDemo(String mode) async {
    _loadShared(demoSong());
    setState(() => _selected = '🐸');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (!mounted) return;
    switch (mode) {
      case 'play':
        _togglePlay();
      case 'picker':
        await _openPicker();
      case 'library':
        if ((await _library.list()).isEmpty) {
          for (final (name, song) in demoLibrary().reversed) {
            await _library.save(
              Song.fresh(
                name: name,
                bpm: song.bpm,
                palette: song.palette,
                selectedEmoji: song.palette.first,
              )..notes = song.notes,
            );
          }
        }
        await _openLibrary();
      case 'export':
        await _openExport();
      case 'midi':
        await _openMidi();
      case 'paywall':
        _openPaywall();
    }
  }

  // Like _loadSong but for an incoming link: no id/name, so it behaves as a
  // fresh unsaved song the recipient can tweak and Save under their own name.
  void _loadShared(SharedSong s) => setState(() {
    if (_notes.isNotEmpty) _snapshotForUndo(); // an unsaved song isn't lost
    _currentId = null;
    _currentName = 'Untitled';
    _applyBpm(s.bpm.clamp(60, 180));
    if (s.palette.isNotEmpty) _palette = List.of(s.palette);
    if (_palette.isNotEmpty) _selected = _palette.first;
    _notes
      ..clear()
      ..addAll(
        s.notes
            .where(
              (n) =>
                  n.gridX >= 0 &&
                  n.gridX < kCols &&
                  n.gridY >= 0 &&
                  n.gridY < _rows,
            )
            .map(
              (n) => Note(
                n.emoji,
                n.gridX,
                n.gridY,
                (_rng.nextDouble() - 0.5) * 0.3,
                _nowMs,
                velocity: n.velocity,
                pitchOffset: n.pitchOffset,
                pitchEdited: n.pitchEdited,
              ),
            ),
      );
  });

  Future<void> _openLibrary() async {
    if (_playing) _togglePlay();
    Widget sheet() => _LibrarySheet(
      library: _library,
      rows: _rows,
      currentId: _currentId,
      onLoad: (s) {
        _loadSong(s);
        Navigator.pop(context);
      },
    );
    if (ComposerLayout.of(context).sideways) {
      await showSidePanel<void>(
        context,
        title: 'SONGS',
        color: Toy.purple,
        titleColor: Colors.white,
        builder: (_) => sheet(),
      );
      return;
    }
    await showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchor(context),
      // Its own fixed height, not the default 9/16 cap, which on half of an
      // open iPhone Duo would show barely two songs.
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => sheet(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _linkSub?.cancel();
    _clockOut?.dispose();
    _ticker.dispose();
    _engine.dispose();
    _purchases.removeListener(_onMonetizationChange);
    _purchases.dispose();
    _midi.removeListener(_onMidiDevices);
    _midi.dispose();
    _repaint.dispose();
    _handsetScroll.dispose();
    _paletteScroll.dispose();
    super.dispose();
  }

  // Premium paywall opened on purpose (the header Premium button or the trial
  // banner). Fire-and-forget: the purchase manager's customer-info listener
  // updates state on completion.
  void _openPaywall() {
    _paywallAt = DateTime.now();
    presentEmojioPaywall(context, _purchases);
  }

  void _openPurchases() {
    presentEmojioPurchases(context, _purchases);
  }

  @override
  Widget build(BuildContext context) {
    if (_bootError != null) return _errorScreen(_bootError!);
    if (_manifest == null) return const SplashScreen();
    // Chosen from the window's size (and fold) on every build, so a resize or
    // a fold mid-session re-lays the composer out.
    final layout = ComposerLayout.of(context);
    if (layout.sideways) return _sidewaysComposer(layout);
    _moreOpen = false; // only a sideways phone has it
    _shownSticker = null;
    if (layout.pose == ComposerPose.table) return _tableComposer(layout);
    if (layout.pose == ComposerPose.upright) return _uprightComposer(layout);
    // Edge-to-edge: the coloured bars run to every screen edge. The blue header
    // owns the top (including the status-bar inset), so the top of the screen is
    // always blue; the trial ribbon, if any, sits just beneath it. Side insets
    // (the closed iPhone Duo's camera strip) keep content in, colour out.
    final topInset = MediaQuery.paddingOf(context).top;
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, // bars span full width
        children: [
          _header(layout, topInset: topInset),
          if (_showTrialBanner) _trialBanner(layout.verticalBand),
          _paletteBar(layout),
          Expanded(child: _sideInset(_staff(layout))),
        ],
      ),
    );
  }

  bool get _showTrialBanner =>
      !_purchases.unlocked && _trial.active && storeDemo == null;

  // Over a vertical fold the ribbon (one tap target, end to end) keeps to the
  // left half; the rest of the strip stays ribbon-coloured.
  Widget _trialBanner(Rect? band) {
    final pad = MediaQuery.paddingOf(context);
    final banner = TrialBanner(trial: _trial, onTap: _openPaywall);
    return ColoredBox(
      color: Toy.highlight,
      child: Padding(
        padding: EdgeInsets.only(left: pad.left, right: pad.right),
        child: band == null
            ? banner
            : Row(
                children: [
                  SizedBox(width: band.left - pad.left, child: banner),
                ],
              ),
      ),
    );
  }

  /// [child] kept inside the window's side safe area, on staff paper.
  Widget _sideInset(Widget child) {
    final pad = MediaQuery.paddingOf(context);
    if (pad.left == 0 && pad.right == 0) return child;
    return ColoredBox(
      color: Colors.white,
      child: Padding(
        padding: EdgeInsets.only(left: pad.left, right: pad.right),
        child: child,
      ),
    );
  }

  // ---- table: an open iPhone Duo stood on a table, or an upright iPad ----
  // The staff, to watch, on the top half; the palette and every control, to
  // touch, on the bottom half; nothing in the band between them.
  Widget _tableComposer(ComposerLayout layout) {
    final band = layout.band!;
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: band.top,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // The status bar sits on the header's blue.
                Container(
                  height: pad.top + 4,
                  decoration: const BoxDecoration(
                    color: Toy.header,
                    border: Border(
                      bottom: BorderSide(color: Toy.text, width: 4),
                    ),
                  ),
                ),
                Expanded(child: _sideInset(_staff(layout))),
              ],
            ),
          ),
          SizedBox(height: band.height, child: const _FoldSpine()),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_showTrialBanner) _trialBanner(null),
                _paletteBar(layout),
                Expanded(child: _tableDeck(pad)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---- sideways: a phone on its side ----
  // The bars stand at the edges, controls on the left and stickers on the
  // right, so the staff between them has the full height and all 15 rows stay
  // big enough to tap. The bars' colours run on into the side insets (the
  // notch); the controls stay clear of them.
  static const double _railWidth = 98; // the control rail, before its inset
  static const double _stickerRailWidth = 65;

  Widget _sidewaysComposer(ComposerLayout layout) {
    final pad = MediaQuery.paddingOf(context);
    final railRight = pad.left + _railWidth;
    return PopScope(
      canPop: !_moreOpen,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _closeMore();
      },
      child: Scaffold(
        // A keyboard (naming a song) covers the music rather than squash it.
        resizeToAvoidBottomInset: false,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Android's status bar sits on the header's blue.
            if (pad.top > 0)
              Container(
                height: pad.top,
                decoration: const BoxDecoration(
                  color: Toy.header,
                  border: Border(bottom: BorderSide(color: Toy.text, width: 3)),
                ),
              ),
            Expanded(
              child: Stack(
                children: [
                  Positioned.fill(
                    left: railRight,
                    child: ExcludeSemantics(
                      excluding: _moreOpen,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: _staff(layout)),
                          _stickerRail(pad),
                        ],
                      ),
                    ),
                  ),
                  if (_pitchPickerOpen) ...[
                    // A tap anywhere else puts the pitch choices away.
                    Positioned.fill(
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: _togglePitchPicker,
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      child: CompositedTransformFollower(
                        link: _pitchLink,
                        showWhenUnlinked: false,
                        targetAnchor: Alignment.centerLeft,
                        followerAnchor: Alignment.centerRight,
                        offset: const Offset(-20, 0),
                        child: _pitchPopover(optionSize: 44),
                      ),
                    ),
                  ],
                  if (_moreOpen) ...[
                    Positioned.fill(
                      left: railRight,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        excludeFromSemantics: true,
                        onTap: _closeMore,
                        child: const ColoredBox(color: kPanelScrim),
                      ),
                    ),
                    Positioned(
                      left: railRight,
                      top: 0,
                      bottom: 0,
                      width: math.min(
                        kPanelWidth - 1,
                        layout.size.width - railRight - 40,
                      ),
                      child: _morePanel(),
                    ),
                  ],
                  Positioned(
                    left: 0,
                    top: 0,
                    bottom: 0,
                    width: railRight,
                    child: _controlRail(pad),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _closeMore() {
    if (_moreOpen) setState(() => _moreOpen = false);
  }

  static const _railDeco = BoxDecoration(
    color: Toy.header,
    border: Border(right: BorderSide(color: Toy.text, width: 3)),
  );

  // Brand, Play, tempo, Undo and More. On a short window the buttons give up
  // height evenly, never below a finger's 44.
  Widget _controlRail(EdgeInsets pad) {
    final copy = PaywallCopy.of(context);
    Widget button({
      Key? key,
      required String label,
      required double height,
      Color color = Colors.white,
      Color textColor = Toy.text,
      String? emoji,
      IconData? icon,
      String? tooltip,
      TextStyle? style,
      bool across = false,
      required VoidCallback onPressed,
    }) => SizedBox(
      key: key,
      width: 80,
      height: height,
      child: ToyButton(
        label: label,
        tooltip: tooltip,
        color: color,
        radius: 12,
        padding: const EdgeInsets.all(3),
        onPressed: onPressed,
        content: ToyFace(
          emoji: emoji,
          icon: icon,
          label: label,
          across: across,
          style: style ?? Toy.label(9, textColor),
        ),
      ),
    );
    return DecoratedBox(
      decoration: _railDeco,
      child: LayoutBuilder(
        builder: (context, box) {
          const brand = 44.0, gap = 12.0, end = 6.0;
          const play = 70.0, tempo = 50.0, small = 62.0;
          final room = box.maxHeight - pad.bottom - brand - gap * 3 - end;
          final k = math.min(1.0, room / (play + tempo + small * 2));
          double h(double full) => math.max(44, full * k);
          return SingleChildScrollView(
            padding: EdgeInsets.only(
              left: pad.left + 7,
              bottom: pad.bottom + end,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 82,
                  height: brand,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: SizedBox(
                      height: brand,
                      child: _brandTitle(small: true),
                    ),
                  ),
                ),
                button(
                  label: _playing ? 'Stop' : 'Play',
                  emoji: _playing ? '⏹️' : '▶️',
                  color: _playing ? Toy.red : Toy.green,
                  textColor: Colors.white,
                  height: h(play),
                  onPressed: _playStopPressed,
                ),
                const SizedBox(height: gap),
                button(
                  label: '${_bpm.round()}',
                  emoji: '🎛️',
                  tooltip: 'Tempo, ${_bpm.round()} beats per minute',
                  across: true,
                  height: h(tempo),
                  onPressed: _openTempo,
                ),
                const SizedBox(height: gap),
                button(
                  label: 'Undo',
                  emoji: '↩️',
                  textColor: _undoStack.isEmpty ? Toy.line : Toy.text,
                  height: h(small),
                  onPressed: _undo,
                ),
                const SizedBox(height: gap),
                // Stands in for Export and Share as the iPad's share-sheet
                // anchor: their own buttons are gone once the panel closes.
                SizedBox(
                  key: _exportKey,
                  child: button(
                    key: _shareKey,
                    label: copy.more,
                    icon: Icons.menu_rounded,
                    color: _moreOpen ? Toy.highlight : Colors.white,
                    style: copy.label(9),
                    height: h(small),
                    onPressed: () => setState(() => _moreOpen = !_moreOpen),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  // Every button the rail has no room for, in the header's order and colours,
  // under the trial ribbon while there is one.
  Widget _morePanel() {
    final copy = PaywallCopy.of(context);
    Widget tile(
      String label,
      String emoji,
      Color color,
      Color textColor,
      VoidCallback onPressed, {
      bool locked = false,
    }) => ToyButton(
      label: label,
      color: color,
      radius: 12,
      locked: locked,
      padding: const EdgeInsets.all(4),
      onPressed: () {
        _closeMore();
        onPressed();
      },
      content: ToyFace(
        emoji: emoji,
        label: label,
        across: true,
        locked: locked,
        style: Toy.label(10, textColor),
      ),
    );
    final tiles = [
      if (!_purchases.unlocked)
        tile('Premium', '⭐', Toy.accent, Colors.white, _openPaywall),
      tile('New', '✨', Colors.white, Toy.text, _newSong),
      tile('Random', '🎲', Colors.white, Toy.text, _randomize),
      tile('Save', '💾', Toy.highlight, Toy.text, _saveFlow),
      tile('Songs', '📂', Toy.purple, Colors.white, _openLibrary),
      tile('Export', '📤', Toy.purple, Colors.white, _openExport),
      tile('Share', '🔗', Toy.accent, Colors.white, _shareSong),
      tile('MIDI', '🎹', Toy.green, Colors.white, _openMidi, locked: !_midiOn),
    ];
    final panel = SidePanel(
      title: copy.more.toUpperCase(),
      titleStyle: copy.label(10),
      color: Toy.header,
      background: Toy.header,
      fromLeft: true,
      onClose: _closeMore,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_showTrialBanner)
            TrialBanner(
              trial: _trial,
              onTap: () {
                _closeMore();
                _openPaywall();
              },
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                const gap = 14.0, top = 14.0, end = 8.0;
                final bottom = MediaQuery.paddingOf(context).bottom + end;
                final rows = (tiles.length + 1) ~/ 2;
                final h =
                    ((box.maxHeight - top - bottom - gap * (rows - 1)) / rows)
                        .clamp(44.0, 58.0);
                return SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(21, top, 24, bottom),
                  child: Column(
                    children: [
                      for (var r = 0; r < rows; r++) ...[
                        if (r > 0) const SizedBox(height: gap),
                        SizedBox(
                          height: h,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Expanded(child: tiles[r * 2]),
                              const SizedBox(width: gap),
                              Expanded(
                                child: r * 2 + 1 < tiles.length
                                    ? tiles[r * 2 + 1]
                                    : const SizedBox(),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
    if (MediaQuery.disableAnimationsOf(context)) return panel;
    // Slides out from behind the rail.
    return ClipRect(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 1, end: 0),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOutCubic,
        builder: (context, t, child) =>
            FractionalTranslation(translation: Offset(-t, 0), child: child),
        child: panel,
      ),
    );
  }

  // The stickers in a column that scrolls, over a pinned add button. The
  // chosen one is lit, and holding it offers its pitch.
  Widget _stickerRail(EdgeInsets pad) {
    // A loaded song's chosen sticker may not be one of its set.
    final stickers = [
      if (!_palette.contains(_selected)) _selected,
      ..._palette,
    ];
    while (_stickerKeys.length < stickers.length) {
      _stickerKeys.add(GlobalKey());
    }
    if (_shownSticker != _selected) {
      _shownSticker = _selected;
      final key = _stickerKeys[stickers.indexOf(_selected)];
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final edge in const [
          ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
          ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        ]) {
          final c = key.currentContext;
          if (c != null && c.mounted) {
            Scrollable.ensureVisible(c, alignmentPolicy: edge);
          }
        }
      });
    }
    final chosen = stickers.indexOf(_selected);
    return Container(
      width: _stickerRailWidth + pad.right,
      decoration: const BoxDecoration(
        color: Toy.panel,
        border: Border(left: BorderSide(color: Toy.text, width: 3)),
      ),
      padding: EdgeInsets.only(left: 4, right: pad.right),
      child: Column(
        children: [
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(top: 6),
              child: Column(
                children: [
                  for (final (i, e) in stickers.indexed)
                    SizedBox(
                      key: _stickerKeys[i],
                      height: 53,
                      child: Center(
                        child: i == chosen
                            ? CompositedTransformTarget(
                                link: _pitchLink,
                                child: _railSticker(e, on: true),
                              )
                            : _railSticker(e, on: false),
                      ),
                    ),
                ],
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: 4, bottom: math.max(8, pad.bottom)),
            child: Semantics(
              button: true,
              label: 'Add a sound',
              onTap: _openPicker,
              child: ExcludeSemantics(
                child: GestureDetector(
                  onTap: _openPicker,
                  child: Container(
                    width: 46,
                    height: 46,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: const Color(0xFFECEFF1),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Toy.line, width: 3),
                    ),
                    child: const Icon(Icons.add_rounded, color: Toy.text),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _railSticker(String e, {required bool on}) => Semantics(
    button: true,
    selected: on,
    label: 'Sound $e',
    hint: on ? 'Long press to change pitch' : null,
    value: on && _pitchManuallySet ? _pitchName(_selectedPitchOffset) : null,
    onTap: () => _select(e),
    onLongPress: on ? _togglePitchPicker : null,
    child: ExcludeSemantics(
      child: GestureDetector(
        onTap: () => _select(e),
        onLongPress: on ? _togglePitchPicker : null,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? Toy.highlight : Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: on ? Border.all(color: Toy.text, width: 3) : null,
                boxShadow: [
                  on
                      ? const BoxShadow(color: Toy.text, offset: Offset(2, 2))
                      : const BoxShadow(
                          color: Color(0x24000000),
                          offset: Offset(0, 2),
                          blurRadius: 5,
                        ),
                ],
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(e, style: const TextStyle(fontSize: 24)),
              ),
            ),
            // Shows the pitch new notes get; holding the sticker changes it.
            if (on && _pitchManuallySet)
              Positioned(
                right: -3,
                top: -3,
                child: Container(
                  width: 20,
                  height: 20,
                  alignment: Alignment.center,
                  decoration: toyBox(
                    fill: Toy.highlight,
                    radius: 999,
                    border: 2,
                    shadow: false,
                  ),
                  child: FittedBox(
                    child: Text(
                      _pitchSymbol(_selectedPitchOffset),
                      style: Toy.label(8),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  // ---- upright: an iPad held upright, or any tall window without a fold ----
  // The phone's order: the control deck under the status bar (which sits on
  // its blue), the palette under it, then the full staff filling the rest.
  Widget _uprightComposer(ComposerLayout layout) {
    final pad = MediaQuery.paddingOf(context);
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            decoration: _headerDeco,
            padding: EdgeInsets.fromLTRB(
              14 + pad.left,
              10 + pad.top,
              14 + pad.right,
              14,
            ),
            child: _deckControls(),
          ),
          if (_showTrialBanner) _trialBanner(null),
          _paletteBar(layout),
          Expanded(child: _sideInset(_staff(layout))),
        ],
      ),
    );
  }

  // The table's control deck: brand, Play and the tempo slider on one row,
  // every other button wrapped below. Scrolls rather than overflow.
  Widget _tableDeck(EdgeInsets pad) => Container(
    decoration: const BoxDecoration(
      color: Toy.header,
      border: Border(top: BorderSide(color: Toy.text, width: 4)),
    ),
    child: LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          14 + pad.left,
          14,
          14 + pad.right,
          14 + pad.bottom,
        ),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(0, box.maxHeight - 28 - pad.bottom),
          ),
          child: Center(child: _deckControls()),
        ),
      ),
    ),
  );

  // The tablet deck's controls: brand, Play and the tempo slider on one row,
  // every other button wrapped below.
  Widget _deckControls() => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          _brandTitle(),
          const SizedBox(width: 12),
          _playButton(),
          const SizedBox(width: 12),
          Expanded(
            child: LayoutBuilder(
              // The slider takes the rest of the row, less the pill's
              // turtle, rabbit and readout.
              builder: (context, row) => Align(
                alignment: Alignment.centerRight,
                child: _tempo(width: math.max(104, row.maxWidth - 100)),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Wrap(spacing: _barGap, runSpacing: 12, children: _actionButtons()),
    ],
  );

  static const _headerDeco = BoxDecoration(
    color: Toy.header,
    border: Border(bottom: BorderSide(color: Toy.text, width: 4)),
    boxShadow: [BoxShadow(color: Color(0x26000000), offset: Offset(0, 6))],
  );

  // Brand mark — the rounded app icon + wordmark. Always the top-left title
  // (never the song name).
  Widget _brandTitle({bool small = false}) => Semantics(
    button: true,
    label: 'Emojio. Long-press to manage your purchase',
    child: GestureDetector(
      // Long-press the brand for the purchase sheet (restore, or thanks and
      // support once owned) — reachable even after unlocking.
      behavior: HitTestBehavior.opaque,
      onLongPress: _openPurchases,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(small ? 6 : 8),
            child: Image.asset(
              'assets/branding/app_icon.png',
              width: small ? 24 : 34,
              height: small ? 24 : 34,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
            ),
          ),
          SizedBox(width: small ? 5 : 8),
          Text(
            'Emojio',
            // A logo with no room to grow in the rail, so large text leaves it be.
            textScaler: small ? TextScaler.noScaling : null,
            style: Toy.label(small ? 7.5 : 14, Colors.white).copyWith(
              shadows: [
                Shadow(
                  color: Toy.text,
                  offset: small ? const Offset(1, 1) : const Offset(2, 2),
                ),
              ],
            ),
          ),
          SizedBox(width: small ? 0 : 4),
        ],
      ),
    ),
  );

  // Every top-bar button shares Play's size, padding, radius and style — only
  // the colour (and label/emoji) changes.
  // One shared button size so the whole toolbar is a single, even row that
  // fits an iPad in landscape without scrolling.
  static const _barPad = EdgeInsets.symmetric(horizontal: 18, vertical: 14);
  static const _barFont = 13.0;
  static const _barRadius = 10.0;
  static const _barGap = 10.0;

  Widget _barButton({
    Key? key,
    String? label,
    String? emoji,
    required Color color,
    Color textColor = Colors.white,
    String? tooltip,
    bool locked = false,
    required VoidCallback onPressed,
  }) => ToyButton(
    key: key,
    label: label,
    emoji: emoji,
    color: color,
    textColor: textColor,
    tooltip: tooltip,
    locked: locked,
    fontSize: _barFont,
    radius: _barRadius,
    padding: _barPad,
    onPressed: onPressed,
  );

  // The primary target.
  Widget _playButton() => _barButton(
    label: _playing ? 'Stop' : 'Play',
    emoji: _playing ? '⏹️' : '▶️',
    color: _playing ? Toy.red : Toy.green,
    onPressed: _playStopPressed,
  );

  // Creative + utility actions, in the order the user set: Play (prepended)
  // New, Random, Save, Songs, Export, Share, MIDI. All identical to Play but
  // for colour. (_exportKey anchors the export share-sheet on iPad; _shareKey
  // anchors Share's.)
  List<Widget> _actionButtons() => [..._composeActions(), ..._fileActions()];

  // Over a vertical fold the header splits its buttons in two: these on the
  // left half...
  List<Widget> _composeActions() => [
    // Purchase entry point, first so it survives the row scrolling on a
    // handset. The trial ribbon alone wasn't findable — App Review rejected
    // 1.0 for it — so Premium also lives here, shaped like every other button
    // in the app, and shows whenever the unlock isn't owned (trial included).
    if (!_purchases.unlocked)
      _barButton(
        label: 'Premium',
        emoji: '⭐',
        color: Toy.accent,
        onPressed: _openPaywall,
      ),
    _barButton(
      label: 'New',
      emoji: '✨',
      color: Colors.white,
      textColor: Toy.text,
      onPressed: _newSong,
    ),
    _barButton(
      label: 'Random',
      emoji: '🎲',
      color: Colors.white,
      textColor: Toy.text,
      onPressed: _randomize,
    ),
    _barButton(
      label: 'Undo',
      emoji: '↩️',
      color: Colors.white,
      textColor: _undoStack.isEmpty ? Toy.line : Toy.text,
      onPressed: _undo,
    ),
  ];

  // ...and these on the right.
  List<Widget> _fileActions() => [
    _barButton(
      label: 'Save',
      emoji: '💾',
      color: Toy.highlight,
      textColor: Toy.text,
      onPressed: _saveFlow,
    ),
    _barButton(
      label: 'Songs',
      emoji: '📂',
      color: Toy.purple,
      onPressed: _openLibrary,
    ),
    _barButton(
      key: _exportKey,
      label: 'Export',
      emoji: '📤',
      color: Toy.purple,
      onPressed: _openExport,
    ),
    _barButton(
      key: _shareKey,
      label: 'Share',
      emoji: '🔗',
      color: Toy.accent,
      onPressed: _shareSong,
    ),
    _barButton(
      label: 'MIDI',
      emoji: '🎹',
      color: Toy.green,
      locked: !_midiOn,
      onPressed: _openMidi,
    ),
  ];

  // Buttons in a horizontal row that scrolls if it can't all fit, so the header
  // is always exactly one row, with even margins between every button.
  Widget _buttonRow(List<Widget> buttons) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    // Bottom room so the buttons' hard offset shadow isn't clipped.
    padding: const EdgeInsets.only(bottom: 6),
    child: Row(
      children: [
        for (final b in buttons) ...[b, const SizedBox(width: _barGap)],
      ],
    ),
  );

  Widget _header(ComposerLayout layout, {double topInset = 0}) {
    // Same split as the staff: a handset hands the slider to a sheet, a tablet has
    // the room to keep it inline.
    final handset = layout.compact;
    final pad = MediaQuery.paddingOf(context);
    final band = layout.verticalBand;
    if (band != null) return _foldHeader(band, pad, topInset: topInset);
    if (layout.oneRowHeader) {
      // One tidy blue row: brand · Play · actions · tempo.
      return Container(
        decoration: _headerDeco,
        padding: EdgeInsets.fromLTRB(
          14 + pad.left,
          10 + topInset,
          14 + pad.right,
          10,
        ),
        child: Row(
          children: [
            _brandTitle(),
            const SizedBox(width: 12),
            _playButton(),
            const SizedBox(width: 12),
            Expanded(child: _buttonRow(_actionButtons())),
            const SizedBox(width: 10),
            handset ? _tempoButton() : _tempo(width: 104),
          ],
        ),
      );
    }
    // Portrait: brand + tempo (top-right) on the first row; a full-bleed action
    // scroll on the second row — buttons run edge to edge and bleed off the
    // sides instead of clipping inside the header padding.
    return Container(
      decoration: _headerDeco,
      padding: EdgeInsets.only(top: 10 + topInset, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.only(
              left: 14 + pad.left,
              right: 14 + pad.right,
            ),
            child: Row(
              children: [
                _brandTitle(),
                const Spacer(),
                handset ? _tempoButton() : _tempo(width: 120),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // The row bleeds to the window's safe edges, never under a side
          // strip (the closed iPhone Duo's camera).
          Padding(
            padding: EdgeInsets.only(left: pad.left, right: pad.right),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              // Bottom room so the buttons' hard offset shadow isn't clipped by
              // the scroll viewport.
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
              child: Row(
                children: [
                  for (final b in [_playButton(), ..._actionButtons()]) ...[
                    b,
                    const SizedBox(width: _barGap),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // The header over a vertical fold (an open iPhone Duo held like a book): two
  // halves either side of the fold's band, each scrolling on its own, so no
  // button ever sits on the fold. Brand, Play and the composing buttons on the
  // left; the song's buttons and the tempo on the right.
  Widget _foldHeader(Rect band, EdgeInsets pad, {double topInset = 0}) =>
      Container(
        decoration: _headerDeco,
        padding: EdgeInsets.only(top: 10 + topInset, bottom: 10),
        child: Row(
          children: [
            SizedBox(
              width: band.left,
              child: Padding(
                padding: EdgeInsets.only(left: 14 + pad.left),
                child: Row(
                  children: [
                    _brandTitle(),
                    const SizedBox(width: 12),
                    _playButton(),
                    const SizedBox(width: 12),
                    Expanded(child: _FadingRow(children: _composeActions())),
                  ],
                ),
              ),
            ),
            SizedBox(width: band.width),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: 14 + pad.right),
                child: Row(
                  children: [
                    Expanded(child: _FadingRow(children: _fileActions())),
                    const SizedBox(width: 10),
                    _tempo(width: 104),
                  ],
                ),
              ),
            ),
          ],
        ),
      );

  void _setBpm(double v) {
    setState(() => _applyBpm(v));
  }

  // Every tempo change goes through here, so a song that's playing keeps its
  // place at the new tempo, and gear following the clock keeps up.
  void _applyBpm(double v) {
    _bpm = v;
    _transport.setBpm(v, _nowMs);
    if (_clockOut?.isRunning ?? false) _clockOut!.setBpm(v);
  }

  // Dismissal comes free with the sheet: drag it down, tap outside, or press back.
  void _openTempo() {
    _closeMore();
    // The sheet reads _bpm off the page state, so it has to rebuild on the
    // same drag that rebuilds the header behind it.
    Widget sheet({bool titled = true}) => StatefulBuilder(
      builder: (ctx, setSheet) => TempoSheet(
        bpm: _bpm,
        titled: titled,
        onChanged: (v) {
          setSheet(() {});
          _setBpm(v);
        },
      ),
    );
    if (ComposerLayout.of(context).sideways) {
      showSidePanel<void>(
        context,
        title: 'TEMPO',
        builder: (_) =>
            Center(child: SingleChildScrollView(child: sheet(titled: false))),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      anchorPoint: foldAnchor(context),
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => sheet(),
    );
  }

  // Stands in for the pill on a handset. It keeps the BPM on show, so the header
  // gives up nothing by handing the slider to the sheet.
  Widget _tempoButton() => _barButton(
    label: '${_bpm.round()}',
    emoji: '🎛️',
    color: Colors.white,
    textColor: Toy.text,
    tooltip: 'Tempo, ${_bpm.round()} beats per minute',
    onPressed: _openTempo,
  );

  Widget _tempo({double width = 130}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.4),
      borderRadius: BorderRadius.circular(30),
      border: Border.all(color: Toy.text, width: 2),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ExcludeSemantics(
          child: Text('🐢', style: TextStyle(fontSize: 16)),
        ),
        SizedBox(
          width: width,
          child: Slider(
            min: 60,
            max: 180,
            value: _bpm,
            divisions: 120,
            label: '${_bpm.round()} BPM',
            semanticFormatterCallback: (v) => '${v.round()} beats per minute',
            onChanged: _setBpm,
          ),
        ),
        const ExcludeSemantics(
          child: Text('🐇', style: TextStyle(fontSize: 16)),
        ),
        const SizedBox(width: 6),
        ExcludeSemantics(child: Text('${_bpm.round()}', style: Toy.label(9))),
      ],
    ),
  );

  // Active swatch (left) and add button (right) are pinned; the palette set
  // scrolls in the strip between them and slides *behind* both as you swipe.
  static const double _barH = 76.0;
  static const double _activeLeadPad = 76.0; // active swatch width + gap
  static const double _addTrailPad = 70.0; // add button width + gap

  String _pitchSymbol(int offset) => switch (offset) {
    < 0 => 'b',
    > 0 => '#',
    _ => '♮',
  };

  String _pitchName(int offset) => switch (offset) {
    < 0 => 'Flat',
    > 0 => 'Sharp',
    _ => 'Natural',
  };

  Color _pitchFill(int offset, {required bool selected}) {
    if (selected) return Toy.highlight;
    return switch (offset) {
      < 0 => const Color(0xFFE1F5FE),
      > 0 => const Color(0xFFFFEBEE),
      _ => Colors.white,
    };
  }

  void _togglePitchPicker() {
    setState(() => _pitchPickerOpen = !_pitchPickerOpen);
    HapticFeedback.selectionClick();
  }

  void _setPitchOffset(int offset) {
    final next = offset.clamp(-1, 1).toInt();
    setState(() {
      _selectedPitchOffset = next;
      _pitchPickerOpen = false;
      _pitchManuallySet = true;
    });
    HapticFeedback.selectionClick();
    _engine.playEmoji(_selected, 7, pitchOffset: next);
  }

  Widget _paletteBar(ComposerLayout layout) {
    final pad = MediaQuery.paddingOf(context);
    final band = layout.verticalBand;
    final left = 16 + pad.left;
    return Container(
      color: Toy.panel,
      padding: EdgeInsets.fromLTRB(left, 14, 16 + pad.right, 12),
      child: AnimatedSize(
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOut,
        alignment: Alignment.topLeft,
        child: SizedBox(
          height: _pitchPickerOpen ? _barH + 54 : _barH,
          child: band == null
              ? _paletteStrip()
              // The band in this bar's coordinates.
              : _foldPalette(band.shift(Offset(-left, 0))),
        ),
      ),
    );
  }

  static const double _paletteItemExtent = 62.0; // a sticker + its padding

  // The palette over a vertical fold: the active swatch and the first stickers
  // on the left half, the rest and the add button on the right, nothing in
  // the band between. Ten stickers (the cap) fit without scrolling; each half
  // scrolls on its own if not.
  Widget _foldPalette(Rect band) {
    final fit = math.max(
      0,
      ((band.left - _activeLeadPad) / _paletteItemExtent).floor(),
    );
    final first = _palette.take(fit).toList();
    final rest = _palette.skip(fit).toList();
    Widget strip(List<String> items, EdgeInsets padding) =>
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: padding,
          child: SizedBox(
            height: _barH,
            child: Row(children: [for (final e in items) _paletteItem(e)]),
          ),
        );
    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          left: 0,
          top: 0,
          width: band.left,
          height: _barH,
          child: Stack(
            children: [
              Positioned.fill(
                child: strip(
                  first,
                  const EdgeInsets.only(left: _activeLeadPad),
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                height: _barH,
                child: Container(
                  width: _activeLeadPad - 8,
                  color: Toy.panel,
                  alignment: Alignment.centerLeft,
                  child: _activeSwatch(),
                ),
              ),
            ],
          ),
        ),
        Positioned(
          left: band.right,
          right: 0,
          top: 0,
          height: _barH,
          child: Stack(
            children: [
              Positioned.fill(
                child: strip(rest, const EdgeInsets.only(right: _addTrailPad)),
              ),
              Positioned(
                right: 0,
                top: 0,
                height: _barH,
                child: Container(
                  color: Toy.panel,
                  alignment: Alignment.centerRight,
                  child: _addButton(),
                ),
              ),
            ],
          ),
        ),
        if (_pitchPickerOpen)
          Positioned(left: 0, top: _barH + 2, child: _pitchPopover()),
      ],
    );
  }

  Widget _paletteStrip() => Stack(
    clipBehavior: Clip.hardEdge,
    children: [
      // The scrolling set runs the full width but is inset so that, at
      // rest, stickers sit between the two pinned controls; swiping
      // slides them under the opaque active swatch / add button.
      Positioned(
        left: 0,
        right: 0,
        top: 0,
        height: _barH,
        child: SingleChildScrollView(
          controller: _paletteScroll,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.only(
            left: _activeLeadPad,
            right: _addTrailPad,
          ),
          child: SizedBox(
            height: _barH,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [for (final e in _palette) _paletteItem(e)],
            ),
          ),
        ),
      ),
      // Soft shadow the active swatch casts over the strip — fades in
      // over the first few pixels of swipe so stickers read as sliding
      // under it.
      Positioned(
        left: _activeLeadPad - 14,
        top: 0,
        height: _barH,
        width: 16,
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _paletteScroll,
            builder: (context, _) {
              final off = _paletteScroll.hasClients
                  ? _paletteScroll.offset
                  : 0.0;
              final op = (off / 14).clamp(0.0, 1.0);
              return Opacity(
                opacity: op,
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.centerLeft,
                      end: Alignment.centerRight,
                      colors: [
                        Toy.text.withValues(alpha: 0.22),
                        Toy.text.withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
      // Pinned active swatch (left), opaque so the set vanishes behind it.
      Positioned(
        left: 0,
        top: 0,
        height: _barH,
        child: Container(
          width: _activeLeadPad - 8,
          color: Toy.panel,
          alignment: Alignment.centerLeft,
          child: _activeSwatch(),
        ),
      ),
      if (_pitchPickerOpen)
        Positioned(left: 0, top: _barH + 2, child: _pitchPopover()),
      // Pinned add button (right), opaque mask on the far end.
      Positioned(
        right: 0,
        top: 0,
        height: _barH,
        child: Container(
          color: Toy.panel,
          alignment: Alignment.centerRight,
          child: _addButton(),
        ),
      ),
    ],
  );

  Widget _activeSwatch() => Semantics(
    label: _pitchManuallySet
        ? 'Active sound. Long press to change pitch'
        : 'Active sound',
    value: _selected,
    excludeSemantics: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('ACTIVE', style: Toy.label(6)),
        const SizedBox(height: 4),
        GestureDetector(
          onLongPress: _togglePitchPicker,
          child: Container(
            width: 58,
            height: 58,
            alignment: Alignment.center,
            decoration: toyBox(radius: 14),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Center(
                  child: Text(_selected, style: const TextStyle(fontSize: 34)),
                ),
                if (_pitchManuallySet)
                  Positioned(right: 0, top: 0, child: _pitchBadge()),
              ],
            ),
          ),
        ),
      ],
    ),
  );

  Widget _pitchBadge() {
    final symbol = _pitchSymbol(_selectedPitchOffset);
    return Semantics(
      button: true,
      label: 'Change pitch',
      value: _pitchName(_selectedPitchOffset),
      onTap: _togglePitchPicker,
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: _togglePitchPicker,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: toyBox(
              fill: _pitchFill(_selectedPitchOffset, selected: true),
              radius: 999,
              border: 2,
            ),
            child: Text(symbol, style: Toy.label(9)),
          ),
        ),
      ),
    );
  }

  Widget _pitchPopover({double optionSize = 36}) => Material(
    color: Colors.transparent,
    child: Container(
      padding: const EdgeInsets.all(6),
      decoration: toyBox(fill: Colors.white, radius: 12),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _pitchOption(-1, optionSize),
          const SizedBox(width: 6),
          _pitchOption(0, optionSize),
          const SizedBox(width: 6),
          _pitchOption(1, optionSize),
        ],
      ),
    ),
  );

  Widget _pitchOption(int offset, double size) {
    final selected = offset == _selectedPitchOffset;
    return Semantics(
      button: true,
      selected: selected,
      label: _pitchName(offset),
      onTap: () => _setPitchOffset(offset),
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: () => _setPitchOffset(offset),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: size,
            height: size,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _pitchFill(offset, selected: selected),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: Toy.text, width: selected ? 3 : 2),
              boxShadow: [
                BoxShadow(
                  color: Toy.text.withValues(alpha: selected ? 1 : 0.18),
                  offset: const Offset(2, 2),
                ),
              ],
            ),
            child: Text(_pitchSymbol(offset), style: Toy.label(12)),
          ),
        ),
      ),
    );
  }

  Widget _paletteItem(String e) {
    final on = e == _selected;
    final reduceMotion =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 5),
      child: Semantics(
        button: true,
        selected: on,
        label: 'Sound $e',
        onTap: () => _select(e),
        child: ExcludeSemantics(
          child: GestureDetector(
            onTap: () => _select(e),
            child: AnimatedContainer(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 100),
              width: 52,
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: on ? Toy.highlight : Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: on ? Toy.text : Colors.transparent,
                  width: 3,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Toy.text.withValues(alpha: on ? 1 : 0.1),
                    offset: const Offset(3, 3),
                  ),
                ],
              ),
              child: Text(e, style: const TextStyle(fontSize: 30)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _addButton() => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5),
    child: Semantics(
      button: true,
      label: 'Add a sound',
      onTap: _openPicker,
      child: ExcludeSemantics(
        child: GestureDetector(
          onTap: _openPicker,
          child: Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: const Color(0xFFECEFF1),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: const Color(0xFFB0BEC5),
                width: 3,
                style: BorderStyle.solid,
              ),
            ),
            child: const Text('➕', style: TextStyle(fontSize: 22)),
          ),
        ),
      ),
    ),
  );

  // Capture Apple Pencil pressure (finger/mouse report no useful pressure -> full).
  // Pressure-to-volume is Premium; free notes all play at full volume.
  void _capturePressure(PointerEvent e) {
    _lastPressure =
        e.kind == PointerDeviceKind.stylus &&
            _access.allows(PremiumFeature.pencil)
        ? e.pressure.clamp(0.0, 1.0)
        : 1.0;
  }

  // Handset column width — big enough to tap and to keep the emoji from
  // colliding; 16 of these overflow a phone, so the grid scrolls horizontally.
  static const double _handsetStepX = 64.0;
  // Blank staff before the first column, so at rest it sits clear of the
  // gutter's torn edge, which overhangs the grid by up to 16.
  static const double _handsetLead = 16.0;
  static const double _handsetMinStepY = 24.0;
  // On its side a phone has the width for more, narrower columns.
  static const double _sidewaysStepX = 49.0;
  static const double _sidewaysGutter = 94.0;

  /// Keeps the same step at the staff's left edge when a turn changes how wide
  /// the columns are.
  void _keepStaffPlace(double stepX) {
    final was = _staffStepX;
    _staffStepX = stepX;
    if (was == null || was == stepX || !_handsetScroll.hasClients) return;
    final offset = _handsetScroll.positions.first.pixels * stepX / was;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_handsetScroll.hasClients) return;
      final p = _handsetScroll.position;
      _handsetScroll.jumpTo(offset.clamp(0, p.maxScrollExtent).toDouble());
    });
  }

  Widget _staff(ComposerLayout layout) => LayoutBuilder(
    key: layout.compact || layout.sideways ? _phoneStaffKey : null,
    builder: (context, constraints) {
      final reduceMotion =
          MediaQuery.maybeOf(context)?.disableAnimations ?? false;
      final handset = layout.compact || layout.sideways;
      // The full staff runs the window's width, less its side insets, so a
      // vertical fold sits at the band's centre minus the left inset.
      final band = layout.verticalBand;
      // Taller than wide: narrow columns.
      final table =
          layout.pose == ComposerPose.table ||
          layout.pose == ComposerPose.upright;
      final fullSpec = StaffSpec(
        // An upright window's narrow columns would run the last step into
        // the end-repeat sign; give the sign its own room.
        padRight: table ? 40 : 0,
        foldX: band == null
            ? null
            : band.center.dx - MediaQuery.paddingOf(context).left,
        foldGap: math.max(kStaffFoldGap, (band?.width ?? 0) + 16),
        // Narrow columns (a fold's halves, or an upright window) cap the notes
        // so they don't swamp their neighbours, or reach into the fold.
        maxNoteToStep: band != null
            ? 1.0
            : table
            ? 1.15
            : null,
      );
      final labels = _engine.scaleMode == ScaleMode.free
          ? null
          : List.generate(_rows, (i) => _pcName(_engine.midiForRow(i)));
      final showClef = _engine.scaleMode == ScaleMode.free;

      // The note grid. On handset the clef/labels live in a pinned gutter,
      // so the grid draws with only a short lead (clear of the torn edge) and
      // a fixed column width.
      StaffPainter gridPainter({required bool withGutter, StaffSpec? spec}) =>
          StaffPainter(
            foldX: withGutter ? fullSpec.foldX : null,
            padRight: withGutter ? fullSpec.padRight : 0,
            foldGap: withGutter ? fullSpec.foldGap : 0,
            maxNoteToStep: withGutter
                ? fullSpec.maxNoteToStep
                : spec?.maxNoteToStep,
            margins: spec?.margins,
            notes: _notes,
            cols: kCols,
            rows: _rows,
            isPlaying: _playing,
            currentStep: _currentStep,
            playheadFrac: _playheadFrac,
            tMs: _nowMs,
            cursorStep: _playing || !_shuttled ? -1 : _cursorStep,
            rowLabels: withGutter ? labels : null,
            showClef: withGutter && showClef,
            reduceMotion: reduceMotion,
            padLeft: withGutter ? 88.0 : _handsetLead,
            drawGutter: withGutter,
            fixedStepX: spec?.fixedStepX,
          );

      Widget grid(Size size, {StaffSpec? spec, required bool withGutter}) =>
          RepaintBoundary(
            child: ListenableBuilder(
              listenable: _repaint,
              builder: (context, _) => CustomPaint(
                size: size,
                painter: gridPainter(withGutter: withGutter, spec: spec),
              ),
            ),
          );

      Widget body;
      if (!handset) {
        // Tablet / wide: the staff fills the width; drag paints a run of notes.
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        body = Listener(
          onPointerDown: _capturePressure,
          onPointerMove: _capturePressure,
          child: GestureDetector(
            // Over a fold, VoiceOver's activate would tap the staff's centre:
            // the fold's gap, where nothing can be placed.
            excludeFromSemantics: band != null,
            onTapUp: (d) => _toggleAt(
              d.localPosition,
              size,
              spec: fullSpec,
              globalPosition: d.globalPosition,
            ),
            onPanStart: (d) {
              _gestureSaved = false;
              _lastPainted = null;
              _paintAt(d.localPosition, size, spec: fullSpec);
            },
            onPanUpdate: (d) => _paintAt(d.localPosition, size, spec: fullSpec),
            onPanEnd: (_) => _lastPainted = null,
            // Hold a placed note to grab it, then drag to move.
            onLongPressStart: (d) =>
                _grabAt(d.localPosition, size, spec: fullSpec),
            onLongPressMoveUpdate: (d) =>
                _dragTo(d.localPosition, size, spec: fullSpec),
            onLongPressEnd: (_) => _dropNote(),
            child: grid(size, withGutter: true),
          ),
        );
      } else {
        // Handset: frozen clef/label gutter + a horizontally-scrolling grid.
        // Drag scrolls; a tap places/removes a note (no drag-paint, so the
        // scroll and the placement gestures never fight).
        // Never squeeze the rows below a tappable pitch: if the staff is too
        // short for that, it scrolls up and down as well as sideways.
        final stepX = layout.sideways ? _sidewaysStepX : _handsetStepX;
        final gutter = layout.sideways ? _sidewaysGutter : StaffMetrics.gutter;
        _keepStaffPlace(stepX);
        final double h;
        StaffMargins? margins;
        if (layout.sideways) {
          // Every point of height goes to the rows: slim margins, and paper but
          // no row under the home indicator.
          final under = MediaQuery.paddingOf(context).bottom;
          final room = constraints.maxHeight - under;
          final rowsMin = _handsetMinStepY * (_rows - 1);
          final m = math.max(
            12.0,
            math.min(room * 0.035, (room - rowsMin) / 2),
          );
          margins = (top: m, bottom: m + under);
          h = math.max(constraints.maxHeight, rowsMin + m * 2 + under);
        } else {
          final minH = staffHeightForStep(_handsetMinStepY, _rows);
          h = math.max(constraints.maxHeight, minH);
        }
        final spec = StaffSpec(
          padLeft: _handsetLead,
          fixedStepX: stepX,
          maxNoteToStep: layout.sideways ? 0.88 : null,
          margins: margins,
        );
        final gridSize = Size(_handsetLead + kCols * stepX, h);
        body = Stack(
          children: [
            Row(
              children: [
                SizedBox(
                  width: gutter,
                  height: h,
                  // Repaint with the staff so the clef's play-time rainbow
                  // animates (the ticker bumps _repaint each frame).
                  child: RepaintBoundary(
                    child: ListenableBuilder(
                      listenable: _repaint,
                      builder: (context, _) => CustomPaint(
                        painter: StaffGutterPainter(
                          rows: _rows,
                          rowLabels: labels,
                          showClef: showClef,
                          isPlaying: _playing,
                          tMs: _nowMs,
                          margins: margins,
                          lineLeft: layout.sideways ? 6 : 20,
                        ),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _handsetScroll,
                    scrollDirection: Axis.horizontal,
                    child: Listener(
                      onPointerDown: _capturePressure,
                      child: GestureDetector(
                        onTapUp: (d) => _toggleAt(
                          d.localPosition,
                          gridSize,
                          spec: spec,
                          globalPosition: d.globalPosition,
                        ),
                        // Hold a placed note to grab it, then drag to move
                        // (holding still wins over the horizontal scroll).
                        onLongPressStart: (d) =>
                            _grabAt(d.localPosition, gridSize, spec: spec),
                        onLongPressMoveUpdate: (d) =>
                            _dragTo(d.localPosition, gridSize, spec: spec),
                        onLongPressEnd: (_) => _dropNote(),
                        child: grid(gridSize, withGutter: false, spec: spec),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            // Torn-paper right edge of the clef gutter — the notes read as
            // scrolling under the ripped edge of the staff paper. Always
            // shown: the handset grid always runs wider than the screen, and
            // the rip is what says the staff scrolls.
            Positioned(
              left: gutter - 8,
              top: 0,
              bottom: 0,
              width: 24,
              child: IgnorePointer(
                child: CustomPaint(
                  painter: TornEdgePainter(rows: _rows, margins: margins),
                ),
              ),
            ),
          ],
        );
        if (h > constraints.maxHeight) {
          body = SingleChildScrollView(
            child: SizedBox(height: h, child: body),
          );
        }
      }

      return Semantics(
        container: true,
        label: 'Music staff',
        hint: 'Tap a spot to place or remove a sound',
        value: '${_notes.length} sound${_notes.length == 1 ? '' : 's'} placed',
        child: body,
      );
    },
  );

  Widget _errorScreen(String msg) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('🔇', style: TextStyle(fontSize: 48)),
              const SizedBox(height: 12),
              Text(
                "Emojio couldn't start",
                textAlign: TextAlign.center,
                style: Toy.label(12),
              ),
              const SizedBox(height: 10),
              Text(
                'Close Emojio and open it again.\n'
                'Your saved songs are safe.',
                textAlign: TextAlign.center,
                style: Toy.label(8).copyWith(height: 1.6),
              ),
              const SizedBox(height: 16),
              const SelectableText(
                'Still stuck? brendan@madewithbestpractice.com',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              // The cause, for developers only.
              if (kDebugMode) ...[
                const SizedBox(height: 16),
                Text(
                  msg,
                  style: const TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );
}

/// "Name your song" dialog. Owns its [TextEditingController] as state so it's
/// disposed only when the dialog is fully gone — disposing it synchronously
/// after `showDialog` returns crashes as the exit animation still rebuilds the
/// field ("TextEditingController used after being disposed").
class _NameDialog extends StatefulWidget {
  final String initial;
  const _NameDialog({required this.initial});
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _ctrl = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  // Keeps the keyboard up when the phone turns.
  final _field = GlobalKey();

  String _clean(String v) => v.trim().isEmpty ? 'Untitled' : v.trim();

  @override
  Widget build(BuildContext context) {
    const title = Text('Name your song', style: TextStyle(fontSize: 14));
    final field = TextField(
      key: _field,
      controller: _ctrl,
      autofocus: true,
      style: const TextStyle(fontSize: 12),
      decoration: const InputDecoration(hintText: 'e.g. Happy Robot'),
      onSubmitted: (v) => Navigator.pop(context, _clean(v)),
    );
    final actions = [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _clean(_ctrl.text)),
        child: const Text('Save'),
      ),
    ];
    if (!ComposerLayout.of(context).sideways) {
      return AlertDialog(title: title, content: field, actions: actions);
    }
    // The keyboard leaves a sideways phone a strip 125 to 180 tall: everything
    // on two lines, at the top of it.
    return Dialog(
      alignment: Alignment.topCenter,
      insetPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 10, 18, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(child: field),
                  const SizedBox(width: 12),
                  for (final a in actions) ...[const SizedBox(width: 6), a],
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Bottom sheet listing saved songs with a mini staff preview.
class _LibrarySheet extends StatefulWidget {
  final SongLibrary library;
  final int rows;
  final String? currentId;
  final void Function(Song) onLoad;
  const _LibrarySheet({
    required this.library,
    required this.rows,
    required this.currentId,
    required this.onLoad,
  });

  @override
  State<_LibrarySheet> createState() => _LibrarySheetState();
}

class _LibrarySheetState extends State<_LibrarySheet> {
  late Future<List<Song>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.library.list();
  }

  void _reload() => setState(() => _future = widget.library.list());

  String _ago(int ms) {
    if (ms == 0) return '';
    final d = DateTime.now().difference(
      DateTime.fromMillisecondsSinceEpoch(ms),
    );
    if (d.inMinutes < 1) return 'just now';
    if (d.inHours < 1) return '${d.inMinutes}m ago';
    if (d.inDays < 1) return '${d.inHours}h ago';
    return '${d.inDays}d ago';
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 420,
      child: FutureBuilder<List<Song>>(
        future: _future,
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final songs = snap.data!;
          if (songs.isEmpty) {
            return Center(
              child: Text(
                'No saved songs yet.\nTap Save to keep one.',
                textAlign: TextAlign.center,
                style: Toy.label(9).copyWith(height: 1.6),
              ),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: songs.length,
            separatorBuilder: (_, _) => const Divider(height: 1),
            itemBuilder: (context, i) {
              final s = songs[i];
              final selected = s.id == widget.currentId;
              final ago = _ago(s.updatedAt);
              return InkWell(
                onTap: () => widget.onLoad(s),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  child: Row(
                    children: [
                      // A colourful cover of the song's palette stickers.
                      Container(
                        width: 118,
                        height: 56,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: Toy.panel,
                          border: Border.all(color: Toy.text, width: 2),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          s.palette.take(4).join(' '),
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: const TextStyle(fontSize: 20, height: 1),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.name.isEmpty ? 'Untitled' : s.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Toy.label(
                                11,
                                selected ? Toy.accent : Toy.text,
                              ),
                            ),
                            const SizedBox(height: 7),
                            Text(
                              '${s.notes.length} notes · ${s.bpm.round()} BPM${ago.isEmpty ? '' : ' · $ago'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Toy.label(7, Toy.line),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.delete_outline, color: Toy.text),
                        tooltip: 'Delete',
                        onPressed: () async {
                          final confirmed = await showDialog<bool>(
                            context: context,
                            anchorPoint: foldAnchor(context),
                            builder: (ctx) => AlertDialog(
                              title: const Text('Delete song?'),
                              content: Text(
                                'Delete "${s.name.isEmpty ? 'Untitled' : s.name}"? This can\'t be undone.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Cancel'),
                                ),
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Delete'),
                                ),
                              ],
                            ),
                          );
                          if (confirmed == true) {
                            await widget.library.delete(s.id);
                            _reload();
                          }
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// The band over a horizontal fold between the table's two halves: toy-paper
/// stripes, nothing to read and nothing to tap.
class _FoldSpine extends StatelessWidget {
  const _FoldSpine();

  @override
  Widget build(BuildContext context) => const DecoratedBox(
    decoration: BoxDecoration(
      color: Toy.bg,
      border: Border(
        top: BorderSide(color: Toy.text, width: 4),
        bottom: BorderSide(color: Toy.text, width: 4),
      ),
    ),
  );
}

/// A header row of buttons that scrolls sideways and fades out at whichever
/// end has more to scroll to, so a button cut by the fold's band reads as
/// "more this way" instead of a stray sliver.
class _FadingRow extends StatefulWidget {
  const _FadingRow({required this.children});

  final List<Widget> children;

  @override
  State<_FadingRow> createState() => _FadingRowState();
}

class _FadingRowState extends State<_FadingRow> {
  static const double _fade = 32;
  final _scroll = ScrollController();
  bool _moreLeft = false, _moreRight = false;

  void _measure() {
    if (!_scroll.hasClients || !_scroll.position.hasContentDimensions) return;
    final p = _scroll.position;
    final left = p.pixels > p.minScrollExtent + 0.5;
    final right = p.pixels < p.maxScrollExtent - 0.5;
    if (left != _moreLeft || right != _moreRight) {
      setState(() {
        _moreLeft = left;
        _moreRight = right;
      });
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _measure();
    });
    final row = NotificationListener<ScrollMetricsNotification>(
      onNotification: (_) {
        _measure();
        return false;
      },
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (_) {
          _measure();
          return false;
        },
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          // Bottom room so the buttons' hard offset shadow isn't clipped.
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(
            children: [
              for (final b in widget.children) ...[
                b,
                const SizedBox(width: _HarnessPageState._barGap),
              ],
            ],
          ),
        ),
      ),
    );
    if (!_moreLeft && !_moreRight) return row;
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (r) {
        final f = r.width <= 0 ? 0.0 : (_fade / r.width).clamp(0.0, 0.5);
        return LinearGradient(
          colors: [
            _moreLeft ? Colors.transparent : Colors.black,
            Colors.black,
            Colors.black,
            _moreRight ? Colors.transparent : Colors.black,
          ],
          stops: [0, f, 1 - f, 1],
        ).createShader(r);
      },
      child: row,
    );
  }
}
