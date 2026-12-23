import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';

/// Tracks the reverse trial: Premium is free for the first [trialDays] days,
/// then the app drops to the free tier (never to a wall). The first-launch
/// timestamp lives in
/// the **Keychain** (via flutter_secure_storage), which survives app deletion
/// on iOS — so deleting/reinstalling can't reset the trial, and no server is
/// needed. (Guideline 3.1.1 sanctions a developer-run trial on a non-consumable.)
///
/// Where the Keychain can't be used (-34018 when entitlements are missing), the
/// timestamp goes in a file in app support instead. Without that the trial
/// would start again at every launch and never end.
///
/// Not hardened against device-clock changes; that would need server-side
/// validation, unnecessary for this app.
class TrialManager {
  static const int trialDays = 3;
  static const _key = 'emojio.trial_start_ms';

  final FlutterSecureStorage _store;
  final Future<File> Function() _file;
  final DateTime Function() _now;
  DateTime? _start;

  TrialManager({
    FlutterSecureStorage? store,
    Future<File> Function()? file,
    DateTime Function()? now,
  }) : _store = store ?? const FlutterSecureStorage(),
       _file = file ?? _defaultFile,
       _now = now ?? DateTime.now;

  static Future<File> _defaultFile() async =>
      File('${(await getApplicationSupportDirectory()).path}/trial_start');

  /// Reads the stored start, or stamps "now" on the very first launch. Never
  /// throws: with nowhere to keep the start, this session runs as Premium.
  Future<void> ensureStarted() async {
    int? ms;
    var keychain = true;
    try {
      ms = int.tryParse(await _store.read(key: _key) ?? '');
    } catch (e) {
      debugPrint('trial: keychain unreadable: $e');
      // Don't write there either: the real start may only be out of reach.
      keychain = false;
    }
    if (ms != null) {
      _start = DateTime.fromMillisecondsSinceEpoch(ms);
      return;
    }
    ms = await _readFile();
    final start = ms ?? _now().millisecondsSinceEpoch;
    _start = DateTime.fromMillisecondsSinceEpoch(start);
    if (keychain) {
      try {
        await _store.write(key: _key, value: '$start');
        return;
      } catch (e) {
        debugPrint('trial: keychain unwritable: $e');
      }
    }
    if (ms == null) await _writeFile(start);
  }

  // A note is owed to anyone seen inside the trial. Someone whose trial was
  // over before this note existed is never told about it now.
  Future<File> _noteFile() async => File('${(await _file()).path}_note');

  /// Remembers to explain the end of the trial when it comes.
  Future<void> oweEndNote() async {
    try {
      final f = await _noteFile();
      await f.parent.create(recursive: true);
      await f.writeAsString('due');
    } catch (e) {
      debugPrint('trial: note unwritable: $e');
    }
  }

  /// Whether the trial has ended without that being explained yet.
  Future<bool> endNoteDue() async {
    try {
      return !active && await (await _noteFile()).exists();
    } catch (_) {
      return false;
    }
  }

  /// The note was shown, or Premium is owned and there is nothing to explain.
  /// False if that couldn't be recorded: better unsaid than said every launch.
  Future<bool> settleEndNote() async {
    try {
      final f = await _noteFile();
      if (await f.exists()) await f.delete();
      return true;
    } catch (e) {
      debugPrint('trial: note undeletable: $e');
      return false;
    }
  }

  Future<int?> _readFile() async {
    try {
      final f = await _file();
      return await f.exists() ? int.tryParse(await f.readAsString()) : null;
    } catch (e) {
      debugPrint('trial: file unreadable: $e');
      return null;
    }
  }

  Future<void> _writeFile(int ms) async {
    try {
      final f = await _file();
      await f.parent.create(recursive: true);
      await f.writeAsString('$ms');
    } catch (e) {
      debugPrint('trial: file unwritable: $e');
    }
  }

  DateTime get _end => (_start ?? _now()).add(const Duration(days: trialDays));

  Duration get remaining {
    final r = _end.difference(_now());
    return r.isNegative ? Duration.zero : r;
  }

  bool get active => remaining > Duration.zero;

  /// Days left, rounded up, so the last hour still reads as "1 day", not "0".
  int get daysLeft =>
      (remaining.inMicroseconds / Duration.microsecondsPerDay).ceil();
}
