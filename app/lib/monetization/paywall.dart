import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../layout.dart';
import '../theme.dart';
import 'access.dart';
import 'grown_up_check.dart';
import 'paywall_copy.dart';
import 'purchases.dart';
import 'trial.dart';

/// Emojio's own Premium sheet, and the only paywall: RevenueCat supplies the
/// product, price, purchase and restore; the sheet is ours. It names the
/// feature that opened it (when there is one), lists everything Premium adds,
/// and always renders *something*: a real buy button when a product loaded,
/// and a plain message plus a retry when one didn't — so a failed product load
/// never reads as a dead tap. Someone who already owns Premium gets a thank-you
/// with Restore instead of a buy button.
///
/// The words come from [PaywallCopy], in the device's language where the store
/// listings have it. They speak to the grown-up holding the iPad: the sheet usually opens
/// because a child tapped a locked sticker.
const kTermsUrl = 'https://emojio-composer.madewithbestpractice.com/terms';
const kPrivacyUrl = 'https://emojio-composer.madewithbestpractice.com/privacy';

class UnlockSheet extends StatefulWidget {
  final PurchaseManager purchases;
  final VoidCallback onClose;

  /// The locked feature the user just reached for, or null when they opened
  /// Premium on purpose (the header button, or a long-press on the logo).
  final PremiumFeature? reason;

  const UnlockSheet({
    super.key,
    required this.purchases,
    required this.onClose,
    this.reason,
  });

  @override
  State<UnlockSheet> createState() => _UnlockSheetState();
}

class _UnlockSheetState extends State<UnlockSheet> {
  PurchaseManager get _p => widget.purchases;
  late PaywallCopy _copy; // set by build
  // Read in initState: a `late final` initializer would only run on first
  // use, after the purchase had landed, and the sheet would never close.
  late final bool _ownedAtOpen;

  /// The grown-up check is up, in the offer's place: children use Emojio, so
  /// it comes before every purchase. Restore spends nothing and stays free of
  /// it, and Emojio isn't in the Kids Category, so the two legal links do too.
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _ownedAtOpen = _p.unlocked;
    _p.addListener(_onChange);
    // Clear a stale note or failure from an earlier visit, and give a product that failed
    // to load at boot (an offline launch, say) another go — the sheet shows a
    // spinner meanwhile instead of a greyed-out button.
    _p.note = null;
    _p.error = null;
    if (!_p.canBuy && !_p.unlocked) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _p.reload();
      });
    }
  }

  @override
  void dispose() {
    _p.removeListener(_onChange);
    super.dispose();
  }

  void _onChange() {
    if (!mounted) return;
    setState(() {});
    // Bought or restored from this sheet — dismiss back to the composer.
    if (_p.unlocked && !_ownedAtOpen) widget.onClose();
  }

  void _answered() {
    if (mounted) setState(() => _asking = false);
  }

  Widget _restoreButton({bool primary = false}) => _p.restoring
      ? const Padding(
          padding: EdgeInsets.symmetric(vertical: 8),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 3, color: Toy.text),
          ),
        )
      : _fit(
          ToyButton(
            label: _copy.restore,
            emoji: '♻️',
            color: primary ? Toy.highlight : Colors.white,
            textColor: Toy.text,
            fontSize: (primary ? 10 : 9) * _copy.labelScale,
            fontFamily: _copy.fontFamily,
            onPressed: _p.restore,
          ),
        );

  /// Terms and Privacy, opened in the browser. [snug]: smaller, for a short
  /// window, so both show without scrolling.
  Widget _legal({bool snug = false}) => Wrap(
    alignment: WrapAlignment.center,
    children: [
      for (final (label, url) in [
        (_copy.terms, kTermsUrl),
        (_copy.privacy, kPrivacyUrl),
      ])
        TextButton(
          style: snug
              ? TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                )
              : null,
          onPressed: () =>
              launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication),
          child: Text(
            label,
            style: _copy.style(
              TextStyle(
                fontSize: snug ? 8 : 12,
                color: Colors.black54,
                decoration: TextDecoration.underline,
              ),
            ),
          ),
        ),
    ],
  );

  Widget _note(String text, [Color color = Toy.text]) => Padding(
    padding: const EdgeInsets.only(top: 16),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: _copy.label(8, color),
    ),
  );

  /// What the last tap came to: one short, human line, never the raw platform
  /// exception, which reads as a crash to a user (or a reviewer).
  List<Widget> _notes() => [
    if (_p.note case final note?
        // Said by the paid-but-locked message already.
        when !(_p.paidNotUnlocked && note == PurchaseNote.nothingToRestore))
      _note(_copy.note(note), note == PurchaseNote.failed ? Toy.red : Toy.text),
    // Developers still get the underlying error to diagnose with; it is
    // compiled out of release builds, so users and reviewers never see it.
    if (kDebugMode && _p.error != null) ...[
      const SizedBox(height: 12),
      Text(
        _p.error!,
        textAlign: TextAlign.center,
        style: Toy.label(6, Toy.line),
      ),
    ],
  ];

  /// Already Premium (opened from the logo): no buy button, just thanks,
  /// Restore for a new device, and where to ask for help.
  Widget _owned() => ComposerLayout.of(context).sideways
      ? SidewaysColumns(
          emoji: '🎉',
          title: Text(_copy.ownedTitle.toUpperCase(), style: _copy.label(12)),
          left: [
            Text(
              PremiumFeature.offered.contains(PremiumFeature.pencil)
                  ? _copy.owned
                  : _copy.ownedNoPencil,
              style: const TextStyle(fontSize: 14, color: Toy.text),
            ),
          ],
          right: [
            _restoreButton(),
            ..._notes(),
            const SizedBox(height: 14),
            SelectableText(
              _copy.questions,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
          footer: TextButton(
            onPressed: widget.onClose,
            child: Text(_copy.done, style: _copy.label(9)),
          ),
        )
      : Container(
          color: Toy.bg,
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('🎉', style: TextStyle(fontSize: 44)),
                const SizedBox(height: 14),
                Text(
                  _copy.ownedTitle.toUpperCase(),
                  textAlign: TextAlign.center,
                  style: _copy.label(13),
                ),
                const SizedBox(height: 10),
                Text(
                  PremiumFeature.offered.contains(PremiumFeature.pencil)
                      ? _copy.owned
                      : _copy.ownedNoPencil,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, color: Toy.text),
                ),
                const SizedBox(height: 18),
                _restoreButton(),
                ..._notes(),
                const SizedBox(height: 14),
                SelectableText(
                  _copy.questions,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 18),
                TextButton(
                  onPressed: widget.onClose,
                  child: Text(_copy.done, style: _copy.label(9)),
                ),
              ],
            ),
          ),
        );

  /// The buy button, or what stands in for it: a spinner while the product
  /// loads or the store sheet is up, and a plain message plus a retry when
  /// the store can't sell right now — never a dead tap. Once the store has
  /// taken the payment, Restore: never the same buy button again.
  Widget _buyArea() {
    if (_p.purchasePending || (_p.loading && !_p.canBuy)) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: CircularProgressIndicator(color: Toy.accent),
      );
    }
    if (_p.paidNotUnlocked) {
      return Column(
        children: [
          SelectableText(
            _p.note == PurchaseNote.nothingToRestore
                ? _copy.paidStillLocked
                : _copy.paidNotUnlocked,
            textAlign: TextAlign.center,
            style: _copy.style(const TextStyle(fontSize: 14, color: Toy.text)),
          ),
          const SizedBox(height: 14),
          _restoreButton(primary: true),
        ],
      );
    }
    if (!_p.canBuy) {
      return Column(
        children: [
          Text(
            _copy.storeUnavailable,
            textAlign: TextAlign.center,
            style: _copy.label(8),
          ),
          const SizedBox(height: 12),
          _fit(
            ToyButton(
              label: _copy.tryAgain,
              emoji: '🔄',
              color: Toy.highlight,
              textColor: Toy.text,
              fontSize: 9 * _copy.labelScale,
              fontFamily: _copy.fontFamily,
              onPressed: _p.reload,
            ),
          ),
        ],
      );
    }
    final price = _p.priceLabel;
    return _fit(
      ToyButton(
        label: price.isEmpty
            ? _copy.getPremium
            : '${_copy.getPremium} — $price',
        emoji: '✨',
        color: Toy.accent,
        fontSize: 11 * _copy.labelScale,
        fontFamily: _copy.fontFamily,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        onPressed: () => setState(() => _asking = true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    _copy = PaywallCopy.of(context);
    return DefaultTextStyle.merge(
      style: _copy.style(const TextStyle()),
      child: _p.unlocked
          ? _owned()
          : _asking
          // Android's back button and a tap outside go back to the offer.
          ? PopScope(
              canPop: false,
              onPopInvokedWithResult: (popped, _) {
                if (!popped) _answered();
              },
              child: GrownUpCheck(
                onPass: () {
                  _answered();
                  _p.buy();
                },
                onCancel: _answered,
              ),
            )
          : _offer(),
    );
  }

  /// The features Premium adds, a row each.
  List<Widget> _featureRows() => [
    for (final f in PremiumFeature.offered)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Text(f.emoji, style: const TextStyle(fontSize: 18)),
            const SizedBox(width: 10),
            Expanded(child: Text(_copy.title(f), style: _copy.label(9))),
          ],
        ),
      ),
  ];

  /// The offer on a phone held sideways: what it adds on the left, the price
  /// and every button on the right, so buying never needs a scroll.
  Widget _offerSideways() {
    final reason = widget.reason;
    return SidewaysColumns(
      emoji: reason?.emoji ?? '✨',
      title: Text(
        (reason == null
                ? _copy.premiumTitle
                : _copy.isPremium(_copy.title(reason)))
            .toUpperCase(),
        style: _copy.label(12),
      ),
      left: [
        if (reason != null) ...[
          Text(
            _copy.blurb(reason),
            style: const TextStyle(fontSize: 13, color: Toy.text),
          ),
          const SizedBox(height: 8),
        ],
        ..._featureRows(),
      ],
      right: [
        Text(
          _copy.oneTime,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 10, color: Colors.black54),
        ),
        const SizedBox(height: 12),
        _buyArea(),
        if (_p.awaitingApproval) _note(_copy.awaitingApproval),
        if (!_p.paidNotUnlocked) ...[
          const SizedBox(height: 10),
          _restoreButton(),
        ],
        ..._notes(),
        const SizedBox(height: 4),
        _legal(snug: true),
      ],
      footer: TextButton(
        onPressed: widget.onClose,
        child: Text(_copy.notNow, style: _copy.label(9)),
      ),
    );
  }

  Widget _offer() {
    if (ComposerLayout.of(context).sideways) return _offerSideways();
    final reason = widget.reason;
    return Container(
      color: Toy.bg,
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(reason?.emoji ?? '✨', style: const TextStyle(fontSize: 44)),
            const SizedBox(height: 14),
            Text(
              (reason == null
                      ? _copy.premiumTitle
                      : _copy.isPremium(_copy.title(reason)))
                  .toUpperCase(),
              textAlign: TextAlign.center,
              style: _copy.label(13),
            ),
            if (reason != null) ...[
              const SizedBox(height: 10),
              Text(
                _copy.blurb(reason),
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14, color: Toy.text),
              ),
            ],
            const SizedBox(height: 18),
            // Everything Premium adds, so one purchase reads as worth it.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: _featureRows(),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              _copy.oneTime,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 18),
            _buyArea(),
            if (_p.awaitingApproval) _note(_copy.awaitingApproval),
            if (!_p.paidNotUnlocked) ...[
              const SizedBox(height: 14),
              _restoreButton(),
            ],
            ..._notes(),
            const SizedBox(height: 14),
            _legal(),
            const SizedBox(height: 8),
            TextButton(
              onPressed: widget.onClose,
              child: Text(_copy.notNow, style: _copy.label(9)),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> _showUnlockSheet(
  BuildContext context,
  PurchaseManager purchases, {
  PremiumFeature? reason,
}) => showModalBottomSheet<void>(
  context: context,
  anchorPoint: foldAnchor(context),
  backgroundColor: Toy.bg,
  isScrollControlled: true,
  constraints: _sidewaysWidth(context),
  useSafeArea: ComposerLayout.of(context).sideways,
  builder: (sheetContext) => UnlockSheet(
    purchases: purchases,
    reason: reason,
    onClose: () => Navigator.of(sheetContext).pop(),
  ),
);

/// Wide enough for two columns when it opens on a phone held sideways;
/// elsewhere null, which keeps Flutter's own width.
BoxConstraints? _sidewaysWidth(BuildContext context) =>
    ComposerLayout.of(context).sideways
    ? const BoxConstraints(maxWidth: 740)
    : null;

/// A sheet on a phone held sideways: the words on the left, under a title with
/// its emoji beside it, and what to do about them on the right. Each side
/// scrolls on its own if it must, so neither can push the other away.
class SidewaysColumns extends StatelessWidget {
  final String emoji;
  final Widget title;
  final List<Widget> left;
  final List<Widget> right;

  /// The way out, kept in view under [right] however far that scrolls.
  final Widget? footer;
  const SidewaysColumns({
    super.key,
    required this.emoji,
    required this.title,
    required this.left,
    required this.right,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final end = 14 + MediaQuery.paddingOf(context).bottom;
    return ColoredBox(
      color: Toy.bg,
      child: Row(
        children: [
          Expanded(
            flex: 11,
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(24, 18, 12, end),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(emoji, style: const TextStyle(fontSize: 30)),
                      const SizedBox(width: 12),
                      Expanded(child: title),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...left,
                ],
              ),
            ),
          ),
          Expanded(
            flex: 10,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: EdgeInsets.fromLTRB(
                      12,
                      18,
                      24,
                      footer == null ? end : 4,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: right,
                    ),
                  ),
                ),
                if (footer != null)
                  Padding(
                    padding: EdgeInsets.fromLTRB(12, 0, 24, end - 8),
                    child: footer,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the purchase flow and resolves once it's dismissed; true if the user
/// now has the unlock. [reason] is the locked feature that opened it, if any.
Future<bool> presentEmojioPaywall(
  BuildContext context,
  PurchaseManager purchases, {
  PremiumFeature? reason,
}) async {
  // The sheet itself retries a product that failed to load at boot, with a
  // spinner, so it opens at once even when the store is slow.
  await _showUnlockSheet(context, purchases, reason: reason);
  return purchases.unlocked;
}

/// The long-press on the logo: the same sheet, which shows a thank-you with
/// Restore to someone who owns Premium. Restore is reachable from here and from
/// the Premium sheet at all times — Guideline 3.1.1 requires it for a
/// non-consumable.
Future<void> presentEmojioPurchases(
  BuildContext context,
  PurchaseManager purchases,
) => _showUnlockSheet(context, purchases);

/// The note on the first launch after the trial: what changed, what stays free,
/// and that saved songs are safe. True if the customer asked to see Premium.
Future<bool> presentTrialOver(BuildContext context) async =>
    await showModalBottomSheet<bool>(
      context: context,
      anchorPoint: foldAnchor(context),
      backgroundColor: Toy.bg,
      isScrollControlled: true,
      constraints: _sidewaysWidth(context),
      useSafeArea: ComposerLayout.of(context).sideways,
      builder: (sheetContext) => TrialOverNote(
        onClose: () => Navigator.of(sheetContext).pop(false),
        onSeePremium: () => Navigator.of(sheetContext).pop(true),
      ),
    ) ??
    false;

/// Keeps a button with a long label, or at a large text size, inside its
/// space. The padding is for the button's hard shadow, which FittedBox clips.
Widget _fit(Widget button) => FittedBox(
  fit: BoxFit.scaleDown,
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 3),
    child: button,
  ),
);

class TrialOverNote extends StatelessWidget {
  final VoidCallback onClose;
  final VoidCallback onSeePremium;
  const TrialOverNote({
    super.key,
    required this.onClose,
    required this.onSeePremium,
  });

  Widget _sideways(PaywallCopy copy) => SidewaysColumns(
    emoji: '🎵',
    title: Text(copy.trialOverTitle.toUpperCase(), style: copy.label(11)),
    left: [
      for (final text in [
        copy.trialOverFree,
        copy.trialOverKept,
        copy.trialOverPremium,
      ])
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            text,
            style: copy.style(const TextStyle(fontSize: 13, color: Toy.text)),
          ),
        ),
    ],
    right: _buttons(copy),
  );

  List<Widget> _buttons(PaywallCopy copy) => [
    _fit(
      ToyButton(
        label: copy.keepComposing,
        color: Toy.highlight,
        textColor: Toy.text,
        fontSize: 10 * copy.labelScale,
        fontFamily: copy.fontFamily,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
        onPressed: onClose,
      ),
    ),
    const SizedBox(height: 10),
    TextButton(
      onPressed: onSeePremium,
      child: Text(copy.seePremium, style: copy.label(9)),
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final copy = PaywallCopy.of(context);
    if (ComposerLayout.of(context).sideways) return _sideways(copy);
    Widget line(String text) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: copy.style(const TextStyle(fontSize: 14, color: Toy.text)),
        ),
      ),
    );
    return Container(
      color: Toy.bg,
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('🎵', style: TextStyle(fontSize: 44)),
            const SizedBox(height: 14),
            Text(
              copy.trialOverTitle.toUpperCase(),
              textAlign: TextAlign.center,
              style: copy.label(12),
            ),
            line(copy.trialOverFree),
            line(copy.trialOverKept),
            line(copy.trialOverPremium),
            const SizedBox(height: 20),
            ..._buttons(copy),
          ],
        ),
      ),
    );
  }
}

/// Slim ribbon shown during the reverse trial (Premium free for the first few
/// days), so the drop back to the free tier is never a surprise. Carries a real
/// [ToyButton]: styled as a flat ribbon it read as a status strip, and App
/// Review couldn't find the purchase behind it.
class TrialBanner extends StatelessWidget {
  final TrialManager trial;
  final VoidCallback onTap;
  const TrialBanner({super.key, required this.trial, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final copy = PaywallCopy.of(context);
    return Material(
      color: Toy.highlight,
      child: InkWell(
        onTap: onTap,
        child: LayoutBuilder(
          builder: (context, box) => _ribbon(
            copy,
            box.maxWidth,
            MediaQuery.textScalerOf(context).scale(10) > 13,
          ),
        ),
      ),
    );
  }

  Widget _ribbon(PaywallCopy copy, double width, bool large) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    child: Row(
      children: [
        const Text('✨', style: TextStyle(fontSize: 15)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(copy.trialLeft(trial.daysLeft), style: copy.label(9)),
        ),
        const SizedBox(width: 8),
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: width * (large ? 0.45 : 0.55)),
          child: _fit(
            ToyButton(
              label: copy.keepPremium,
              color: Toy.accent,
              fontSize: 9 * copy.labelScale,
              fontFamily: copy.fontFamily,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              onPressed: onTap,
            ),
          ),
        ),
      ],
    ),
  );
}
