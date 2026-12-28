import 'dart:io';

import 'package:emojio/monetization/trial.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// A keychain in memory that can refuse reads or writes.
class FakeKeychain extends Fake implements FlutterSecureStorage {
  FakeKeychain({this.readable = true, this.writable = true});
  bool readable, writable;
  final Map<String, String> values = {};

  @override
  dynamic noSuchMethod(Invocation i) {
    final key = i.namedArguments[#key] as String;
    if (i.memberName == #read) {
      return readable
          ? Future<String?>.value(values[key])
          : Future<String?>.error(StateError('-34018'));
    }
    if (i.memberName == #write) {
      if (!writable) return Future<void>.error(StateError('-34018'));
      values[key] = i.namedArguments[#value] as String;
      return Future<void>.value();
    }
    return super.noSuchMethod(i);
  }
}

void main() {
  late Directory dir;
  late DateTime now;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('trial_test');
    now = DateTime(2026, 12, 1, 9);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  TrialManager trial(FakeKeychain k) => TrialManager(
    store: k,
    file: () async => File('${dir.path}/support/trial_start'),
    now: () => now,
  );

  test('lasts three days, counted from the first launch', () async {
    final k = FakeKeychain();
    await trial(k).ensureStarted();
    now = now.add(const Duration(days: 2, hours: 23, minutes: 30));
    final later = trial(k);
    await later.ensureStarted();
    expect(later.active, isTrue);
    expect(later.daysLeft, 1, reason: 'the last half hour is not "0 days"');
    now = now.add(const Duration(hours: 1));
    expect(later.active, isFalse);
    expect(later.daysLeft, 0);
  });

  test('a fresh trial reads as three days', () async {
    final t = trial(FakeKeychain());
    await t.ensureStarted();
    expect(t.daysLeft, 3);
  });

  for (final (name, make) in [
    ('unreadable', () => FakeKeychain(readable: false, writable: false)),
    ('unwritable', () => FakeKeychain(writable: false)),
  ]) {
    test('still ends when the keychain is $name', () async {
      await trial(make()).ensureStarted();
      now = now.add(const Duration(days: 4));
      final later = trial(make());
      await later.ensureStarted();
      expect(later.active, isFalse);
    });
  }

  test('a keychain that is briefly unreadable keeps its real start', () async {
    final k = FakeKeychain();
    await trial(k).ensureStarted();
    final stamped = Map.of(k.values);
    now = now.add(const Duration(days: 4));
    k.readable = false;
    await trial(k).ensureStarted();
    expect(k.values, stamped);
    k.readable = true;
    final later = trial(k);
    await later.ensureStarted();
    expect(later.active, isFalse);
  });

  group('the note after the trial', () {
    test('is due once, to someone who had the trial', () async {
      final k = FakeKeychain();
      final first = trial(k);
      await first.ensureStarted();
      await first.oweEndNote();
      expect(await first.endNoteDue(), isFalse, reason: 'still running');
      now = now.add(const Duration(days: 3, minutes: 1));
      final after = trial(k);
      await after.ensureStarted();
      expect(await after.endNoteDue(), isTrue);
      expect(await after.settleEndNote(), isTrue);
      expect(await after.endNoteDue(), isFalse);
    });

    test('is never due to someone whose trial ended long ago', () async {
      final k = FakeKeychain();
      await trial(k).ensureStarted();
      now = now.add(const Duration(days: 90));
      final later = trial(k);
      await later.ensureStarted();
      expect(await later.endNoteDue(), isFalse);
    });
  });
}
