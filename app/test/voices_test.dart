import 'dart:io';

import 'package:emojio/categories.dart';
import 'package:emojio/manifest.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every emoji in the picker has a voice, and every voice its files', () async {
    final m = await VoiceManifest.load();
    for (final e in kCategories.values.expand((c) => c)) {
      expect(m.voices, contains(m.emojiVoices[e]?.synth), reason: e);
    }
    final used = {
      for (final v in m.voices.values)
        for (final z in v.zones) z.file,
    };
    final bundled = {
      for (final f in Directory(kVoicesDir).listSync())
        if (f.path.endsWith('.ogg')) f.uri.pathSegments.last,
    };
    expect(bundled, used);
  });

  // Retuning an animal may move it by octaves only, or every song that uses it
  // changes key. These are the offsets of 1.1.8.
  test('animals play the notes they always did', () async {
    const semis = {
      '🐶': 0, '🐱': 0, '🐷': 0, '🐸': 0, '🐔': 0, '🦆': 0, '🦁': 0, //
      '🐮': 0, '🐦': 0, '🐺': 0, '🐗': -7, '🦄': 0, '🐰': -5, '🐭': 12,
      '🐻': -5, '🐨': 7, '🐯': 3, '🐵': 10, '🐢': -5, '🐍': 0, '🐝': 0,
      '🐠': 7, '🐬': 12, '🐳': -7, '🦋': 7, '🦊': 5, '🐴': 5, '🐘': -12,
      '🦉': -5, '🐧': 5, '🦅': 5, '🦈': -10,
    };
    final m = await VoiceManifest.load();
    expect(semis.keys, unorderedEquals(kCategories['Animals 🐾']!));
    semis.forEach((e, semi) {
      expect((m.emojiVoices[e]!.semi - semi) % 12, 0, reason: e);
    });
  });
}
