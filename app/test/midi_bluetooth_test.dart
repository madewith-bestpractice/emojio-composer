import 'dart:async';
import 'dart:io';

import 'package:emojio/midi/midi_manager.dart';
import 'package:flutter/services.dart';
import 'package:flutter_midi_command/flutter_midi_command.dart';
import 'package:flutter_midi_command_platform_interface/flutter_midi_command_platform_interface.dart'
    show MidiCommandPlatform;
import 'package:flutter_test/flutter_test.dart';

/// CoreMIDI as the plugin shows it: devices come and go, and one that goes
/// away has lost its connection when it comes back.
class FakeCoreMidi extends MidiCommandPlatform {
  final _setup = StreamController<MidiSetupChange>.broadcast();
  final _data = StreamController<MidiPacket>.broadcast();
  final Map<String, MidiDeviceType> online = {};
  final Set<String> open = {};
  final List<String> connects = [];
  bool refuse = false;

  void appear(String id, [MidiDeviceType type = MidiDeviceType.ble]) {
    online[id] = type;
    _setup.add(MidiSetupChange.deviceAppeared);
  }

  void vanish(String id) {
    online.remove(id);
    open.remove(id);
    _setup.add(MidiSetupChange.deviceDisappeared);
  }

  void press(String id, int note) => _data.add(
    MidiPacket(
      Uint8List.fromList([0x90, note, 100]),
      1,
      MidiDevice(id, id, online[id]!, true),
    ),
  );

  @override
  Future<List<MidiDevice>?> get devices async => [
    for (final e in online.entries)
      MidiDevice(e.key, e.key, e.value, open.contains(e.key)),
  ];

  @override
  Future<void> connectToDevice(MidiDevice device, {List<MidiPort>? ports}) async {
    connects.add(device.id);
    if (refuse) throw StateError('no');
    open.add(device.id);
    device.setConnectionState(MidiConnectionState.connected);
    _setup.add(MidiSetupChange.deviceConnected);
  }

  @override
  void disconnectDevice(MidiDevice device) {
    open.remove(device.id);
    _setup.add(MidiSetupChange.deviceDisconnected);
  }

  @override
  void teardown() {}

  @override
  Stream<MidiPacket>? get onMidiDataReceived => _data.stream;

  @override
  Stream<MidiSetupChange>? get onMidiSetupChanged => _setup.stream;
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const panel = MethodChannel('emojio/bluetooth_midi');
  const paths = MethodChannel('plugins.flutter.io/path_provider');
  late FakeCoreMidi os;
  late MidiManager midi;
  late Directory dir;
  late int panels;

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 20));
  bool connected(String id) =>
      midi.devices.any((d) => d.id == id && midi.isConnected(d));

  setUp(() async {
    panels = 0;
    dir = Directory.systemTemp.createTempSync('midi_test');
    binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(paths, (_) async => dir.path)
      ..setMockMethodCallHandler(panel, (call) async {
        expect(call.method, 'show');
        panels++;
        return true;
      });
    MidiCommand.resetForTest();
    MidiCommand.setPlatformOverride(os = FakeCoreMidi());
    midi = MidiManager();
    await midi.init();
  });
  tearDown(() {
    midi.dispose();
    binding.defaultBinaryMessenger
      ..setMockMethodCallHandler(paths, null)
      ..setMockMethodCallHandler(panel, null);
    dir.deleteSync(recursive: true);
  });

  // The Apple path, which Platform only takes on a Mac here.
  group('Scan Bluetooth', skip: !Platform.isMacOS, () {
    test('a keyboard paired in Apple\'s panel connects and plays', () async {
      final notes = <int>[];
      midi.onNote = (e) => notes.add(e.data1);
      await midi.scanBluetooth();
      expect(panels, 1);
      os.appear('keys');
      await settle();
      expect(connected('keys'), isTrue);
      expect(midi.status, 'Connected: keys');
      expect(os.connects, ['keys'], reason: 'once, not once per event');
      os.press('keys', 60);
      await settle();
      expect(notes, [60]);
    });

    test('disconnecting by hand sticks', () async {
      await midi.scanBluetooth();
      os.appear('keys');
      await settle();
      midi.disconnect(midi.devices.single);
      os.vanish('keys');
      await settle();
      os.appear('keys');
      await settle();
      expect(connected('keys'), isFalse);
      await midi.connect(midi.devices.single);
      expect(connected('keys'), isTrue);
    });

    test('a USB device is never connected uninvited', () async {
      await midi.scanBluetooth();
      os.appear('usb', MidiDeviceType.serial);
      await settle();
      expect(connected('usb'), isFalse);
    });
  });

  test('a keyboard that drops out shows it, then reconnects', () async {
    os.appear('keys');
    await settle();
    expect(os.connects, isEmpty, reason: 'nobody has asked for it yet');
    await midi.connect(midi.devices.single);
    os.vanish('keys');
    await settle();
    expect(midi.devices, isEmpty);
    expect(midi.status, 'Lost the connection to keys');
    os.appear('keys');
    await settle();
    expect(connected('keys'), isTrue);
    expect(os.connects, ['keys', 'keys']);
  });

  test('a refused connection says so and does not loop', () async {
    os.refuse = true;
    os.appear('keys');
    await settle();
    await midi.connect(midi.devices.single);
    await settle();
    expect(connected('keys'), isFalse);
    expect(midi.status, startsWith('Couldn’t connect to keys'));
    expect(os.connects, ['keys']);
  });
}
