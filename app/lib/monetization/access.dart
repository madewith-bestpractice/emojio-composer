import 'package:flutter/foundation.dart';

import '../categories.dart';

/// What Premium (the lifetime unlock, or the first-days reverse trial) adds on
/// top of the free app. Each value also names the paywall's headline, so the
/// sheet can say *why* it opened; the words are in PaywallCopy.
enum PremiumFeature {
  voices('🎨'),
  videoExport('🎬'),
  midi('🎹'),
  pencil('✏️'),
  unlimitedSongs('💾');

  final String emoji;
  const PremiumFeature(this.emoji);

  /// What the paywall may list on this platform. Android has no Apple Pencil,
  /// so it isn't sold there.
  static List<PremiumFeature> get offered => [
    for (final f in values)
      if (f != pencil || defaultTargetPlatform != TargetPlatform.android) f,
  ];
}

/// The single answer to "may the user do this?". Everything gated in the app
/// asks here, so the free/Premium split lives in one place.
///
/// Free: the whole composer, the [freeCategories] sounds, share links, WAV
/// export and up to [freeSongLimit] saved songs. Premium: everything.
///
/// Anything the user already *has* is never taken away: songs that are loaded
/// (shared links, saves made during the trial) play and edit with whatever
/// sounds they hold, and saves over the limit are kept — only new saves stop.
class Access {
  /// Picker categories that are free for everyone. Keys of [kCategories].
  static const freeCategories = {
    'Faces 😀',
    'Animals 🐾',
    'Music 🎵',
    'Drum Kit 🥁',
  };

  static const int freeSongLimit = 3;

  /// Every emoji in a free category.
  static final Set<String> freeVoices = {
    for (final c in freeCategories) ...kCategories[c]!,
  };

  /// True with the lifetime unlock or during the reverse trial.
  final bool premium;
  const Access({required this.premium});

  bool allows(PremiumFeature f) => premium;

  bool canUseVoice(String emoji) => premium || freeVoices.contains(emoji);

  /// Whether one more song may be saved, given how many are saved already.
  bool canSaveAnother(int savedCount) => premium || savedCount < freeSongLimit;

  /// The emoji in [emojis] that are locked, for the picker's 🔒 badges.
  Set<String> lockedAmong(Iterable<String> emojis) => premium
      ? const {}
      : {
          for (final e in emojis)
            if (!canUseVoice(e)) e,
        };
}
