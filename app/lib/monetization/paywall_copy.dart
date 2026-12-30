import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'access.dart';
import 'purchases.dart';

/// The words on Emojio's purchase surfaces (the Premium sheet, the trial
/// ribbon and the note after the trial), and the two on a sideways phone's
/// panels, in every language the store listings have. The rest of the app is
/// in English and has no localization framework; this one class is all they
/// need. Prices never live here: they come
/// from the store.
///
/// Every field is required, so a language can't ship with a line missing.
class PaywallCopy {
  final Locale locale;

  /// Title and blurb for each [PremiumFeature].
  final Map<PremiumFeature, (String, String)> features;

  /// The sheet's headline when a locked [feature] opened it.
  final String Function(String feature) isPremium;
  final String premiumTitle;
  final String oneTime;
  final String getPremium;
  final String restore;
  final String terms;
  final String privacy;
  final String notNow;
  final String tryAgain;
  final String storeUnavailable;
  final String awaitingApproval;

  /// The store took the payment but the unlock hasn't arrived.
  final String paidNotUnlocked;

  /// The same, after a restore that still found nothing.
  final String paidStillLocked;
  final String nothingToRestore;
  final String offline;
  final String restoreOffline;
  final String notAllowed;
  final String failed;
  final String restoreFailed;

  final String ownedTitle;
  final String owned;

  /// [owned] without Apple Pencil, for devices that can't use one.
  final String ownedNoPencil;
  final String questions;
  final String done;

  final String Function(int days) trialLeft;
  final String keepPremium;
  final String trialOverTitle;
  final String trialOverFree;
  final String trialOverKept;
  final String trialOverPremium;
  final String keepComposing;
  final String seePremium;

  /// A sideways phone's button for the rest of the buttons...
  final String more;

  /// ...and what a panel's X is called to VoiceOver and TalkBack.
  final String close;

  /// The grown-up check before a purchase: a number in words, to be typed.
  final String gateTitle;
  final String gateText;
  final String gateWrong;
  final String gateGo;

  /// Said by a screen reader: the delete key, and what is typed so far.
  final String gateDelete;
  final String gateNothingTyped;
  final String Function(String digits) gateTyped;

  /// 21 to 99, no round tens, as this language writes it out.
  final String Function(int n) inWords;

  const PaywallCopy({
    required this.locale,
    required this.features,
    required this.isPremium,
    required this.premiumTitle,
    required this.oneTime,
    required this.getPremium,
    required this.restore,
    required this.terms,
    required this.privacy,
    required this.notNow,
    required this.tryAgain,
    required this.storeUnavailable,
    required this.awaitingApproval,
    required this.paidNotUnlocked,
    required this.paidStillLocked,
    required this.nothingToRestore,
    required this.offline,
    required this.restoreOffline,
    required this.notAllowed,
    required this.failed,
    required this.restoreFailed,
    required this.ownedTitle,
    required this.owned,
    required this.ownedNoPencil,
    required this.questions,
    required this.done,
    required this.trialLeft,
    required this.keepPremium,
    required this.trialOverTitle,
    required this.trialOverFree,
    required this.trialOverKept,
    required this.trialOverPremium,
    required this.keepComposing,
    required this.seePremium,
    required this.more,
    required this.close,
    required this.gateTitle,
    required this.gateText,
    required this.gateWrong,
    required this.gateGo,
    required this.gateDelete,
    required this.gateNothingTyped,
    required this.gateTyped,
    required this.inWords,
  });

  /// The pixel font has no Japanese or Korean, and mixing it in leaves huge
  /// Latin words and gaping spaces. Those two use the system font throughout...
  String? get fontFamily => !const {'ja', 'ko'}.contains(locale.languageCode)
      ? null
      : switch (defaultTargetPlatform) {
          TargetPlatform.iOS => 'CupertinoSystemText',
          TargetPlatform.macOS => '.AppleSystemUIFont',
          _ => 'sans-serif',
        };

  /// ...which is much narrower than the pixel font at the same size.
  double get labelScale => fontFamily == null ? 1 : 1.45;

  /// [style] in this language, so Japanese gets Japanese character forms.
  TextStyle style(TextStyle style) =>
      style.copyWith(locale: locale, fontFamily: fontFamily);

  /// The toy label style, sized and set for this language.
  TextStyle label(double size, [Color color = Toy.text]) =>
      style(Toy.label(size * labelScale, color));

  String title(PremiumFeature f) => features[f]!.$1;
  String blurb(PremiumFeature f) => features[f]!.$2;

  String note(PurchaseNote n) => switch (n) {
    PurchaseNote.nothingToRestore => nothingToRestore,
    PurchaseNote.offline => offline,
    PurchaseNote.restoreOffline => restoreOffline,
    PurchaseNote.notAllowed => notAllowed,
    PurchaseNote.failed => failed,
    PurchaseNote.restoreFailed => restoreFailed,
  };

  static const all = [_en, _es, _pt, _de, _fr, _ja, _ko];

  /// The first of the device's languages we have, or English.
  static PaywallCopy forLocales(Iterable<Locale> locales) {
    for (final l in locales) {
      for (final c in all) {
        if (c.locale.languageCode == l.languageCode) return c;
      }
    }
    return _en;
  }

  /// Read from the device rather than Localizations: the app itself declares
  /// only English, so Localizations would always say English.
  static PaywallCopy of(BuildContext context) =>
      forLocales(View.of(context).platformDispatcher.locales);
}

const _contact = 'brendan@madewithbestpractice.com';

const _en = PaywallCopy(
  locale: Locale('en'),
  features: {
    PremiumFeature.voices: (
      'Every sound',
      'Unlock all the sticker sounds — vehicles, characters, food, sports, '
          'nature and more.',
    ),
    PremiumFeature.videoExport: (
      'Video export',
      'Turn a song into a video to share.',
    ),
    PremiumFeature.midi: (
      'MIDI keyboards',
      'Play and record with a MIDI keyboard or controller.',
    ),
    PremiumFeature.pencil: (
      'Apple Pencil pressure',
      'Press harder for louder notes.',
    ),
    PremiumFeature.unlimitedSongs: (
      'Unlimited songs',
      'Save as many songs as you like (free keeps ${Access.freeSongLimit}).',
    ),
  },
  isPremium: _enIsPremium,
  premiumTitle: 'Emojio Premium',
  oneTime:
      'For grown-ups: a one-time purchase, yours forever.\nNo subscription.',
  getPremium: 'Get Premium',
  restore: 'Restore Purchase',
  terms: 'Terms of Use',
  privacy: 'Privacy Policy',
  notNow: 'Not now',
  tryAgain: 'Try Again',
  storeUnavailable:
      "Purchases aren't available right now.\n"
      'Check your connection and try again.',
  awaitingApproval:
      "Waiting for approval. Premium turns on by itself as soon as it's "
      'approved.',
  paidNotUnlocked:
      "Your payment went through, but Premium isn't on yet. Tap Restore "
      'Purchase to turn it on.',
  paidStillLocked:
      "Your payment went through, but Premium still isn't on. Try Restore "
      "Purchase again in a few minutes, or write to $_contact and we'll help.",
  nothingToRestore: 'No earlier purchase was found for this store account.',
  offline: "Couldn't reach the store. Check your connection and try again.",
  restoreOffline:
      "Couldn't reach the store to look for your purchase. Check your "
      'connection, then tap Restore Purchase again.',
  notAllowed:
      'Purchases are turned off on this device. A grown-up can change that in '
      "the device's settings.",
  failed: "That didn't go through. Please try again.",
  restoreFailed: "The restore didn't go through. Please try again.",
  ownedTitle: 'You have Premium',
  owned:
      'Thanks for supporting Emojio! Every sound, video export, MIDI, Pencil '
      'pressure and unlimited songs are yours, forever.',
  ownedNoPencil:
      'Thanks for supporting Emojio! Every sound, video export, MIDI and '
      'unlimited songs are yours, forever.',
  questions: 'Questions? $_contact',
  done: 'Done',
  trialLeft: _enTrialLeft,
  keepPremium: 'Keep Premium',
  trialOverTitle: 'Your free Premium days are over',
  trialOverFree:
      'Emojio is still free to use. You keep the whole composer, the face 😀, '
      'animal 🐾, music 🎵 and drum 🥁 sounds, share links, WAV export and up '
      'to ${Access.freeSongLimit} saved songs.',
  trialOverKept: 'Songs you already saved stay, and still play.',
  trialOverPremium:
      'More sounds, video export, MIDI and unlimited songs are part of '
      'Premium.',
  keepComposing: 'Keep composing',
  seePremium: 'See Premium',
  more: 'More',
  close: 'Close',
  gateTitle: 'Ask a grown-up',
  gateText: 'Grown-ups: type this number to go on.',
  gateWrong: "That's not it. Here is a new number.",
  gateGo: 'Go on',
  gateDelete: 'Delete the last digit',
  gateNothingTyped: 'Nothing typed yet',
  gateTyped: _enTyped,
  inWords: _enInWords,
);
String _enIsPremium(String f) => '$f is Premium';
String _enTrialLeft(int d) =>
    'Premium free for $d more ${d == 1 ? 'day' : 'days'}';
String _enTyped(String d) => 'Typed $d';
String _enInWords(int n) =>
    '${const ['twenty', 'thirty', 'forty', 'fifty', 'sixty', 'seventy', 'eighty', 'ninety'][n ~/ 10 - 2]}-'
    '${const ['one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine'][n % 10 - 1]}';

// Latin American Spanish: es-MX on the App Store, es-419 and es-US on Play.
const _es = PaywallCopy(
  locale: Locale('es'),
  features: {
    PremiumFeature.voices: (
      'Todos los sonidos',
      'Desbloquea los sonidos de todos los stickers: vehículos, personajes, '
          'comida, deportes, naturaleza y más.',
    ),
    PremiumFeature.videoExport: (
      'Exportar video',
      'Convierte una canción en un video para compartir.',
    ),
    PremiumFeature.midi: (
      'Teclados MIDI',
      'Toca y graba con un teclado o controlador MIDI.',
    ),
    PremiumFeature.pencil: (
      'Presión del Apple Pencil',
      'Presiona con más fuerza para notas más fuertes.',
    ),
    PremiumFeature.unlimitedSongs: (
      'Canciones ilimitadas',
      'Guarda todas las canciones que quieras (gratis: '
          '${Access.freeSongLimit}).',
    ),
  },
  isPremium: _esIsPremium,
  premiumTitle: 'Emojio Premium',
  oneTime:
      'Para adultos: un solo pago y es tuyo para siempre.\nSin suscripción.',
  getPremium: 'Obtener Premium',
  restore: 'Restaurar compra',
  terms: 'Términos de uso',
  privacy: 'Política de privacidad',
  notNow: 'Ahora no',
  tryAgain: 'Reintentar',
  storeUnavailable:
      'Las compras no están disponibles en este momento.\n'
      'Revisa tu conexión e inténtalo de nuevo.',
  awaitingApproval:
      'Esperando aprobación. Premium se activa solo en cuanto se apruebe.',
  paidNotUnlocked:
      'Tu pago se realizó, pero Premium aún no está activo. Toca Restaurar '
      'compra para activarlo.',
  paidStillLocked:
      'Tu pago se realizó, pero Premium sigue sin activarse. Vuelve a tocar '
      'Restaurar compra en unos minutos o escribe a $_contact y te ayudamos.',
  nothingToRestore:
      'No se encontró ninguna compra anterior en esta cuenta de la tienda.',
  offline:
      'No se pudo conectar con la tienda. Revisa tu conexión e inténtalo de '
      'nuevo.',
  restoreOffline:
      'No se pudo conectar con la tienda para buscar tu compra. Revisa tu '
      'conexión y vuelve a tocar Restaurar compra.',
  notAllowed:
      'Las compras están desactivadas en este dispositivo. Un adulto puede '
      'cambiarlo en los ajustes del dispositivo.',
  failed: 'No se completó la compra. Inténtalo de nuevo.',
  restoreFailed: 'No se pudo restaurar la compra. Inténtalo de nuevo.',
  ownedTitle: 'Tienes Premium',
  owned:
      '¡Gracias por apoyar a Emojio! Todos los sonidos, la exportación de '
      'video, MIDI, la presión del Pencil y las canciones ilimitadas son '
      'tuyos para siempre.',
  ownedNoPencil:
      '¡Gracias por apoyar a Emojio! Todos los sonidos, la exportación de '
      'video, MIDI y las canciones ilimitadas son tuyos para siempre.',
  questions: '¿Preguntas? $_contact',
  done: 'Listo',
  trialLeft: _esTrialLeft,
  keepPremium: 'Conservar Premium',
  trialOverTitle: 'Terminaron tus días gratis de Premium',
  trialOverFree:
      'Emojio sigue siendo gratis. Conservas todo el compositor, los sonidos '
      'de caras 😀, animales 🐾, música 🎵 y batería 🥁, los enlaces para '
      'compartir, la exportación WAV y hasta ${Access.freeSongLimit} '
      'canciones guardadas.',
  trialOverKept:
      'Las canciones que ya guardaste se quedan y se siguen escuchando.',
  trialOverPremium:
      'Más sonidos, la exportación de video, MIDI y las canciones ilimitadas '
      'son parte de Premium.',
  keepComposing: 'Seguir componiendo',
  seePremium: 'Ver Premium',
  more: 'Más',
  close: 'Cerrar',
  gateTitle: 'Pide ayuda a un adulto',
  gateText: 'Adultos: escriban este número con cifras para seguir.',
  gateWrong: 'No es ese. Aquí tienes otro número.',
  gateGo: 'Seguir',
  gateDelete: 'Borrar la última cifra',
  gateNothingTyped: 'Aún no has escrito nada',
  gateTyped: _esTyped,
  inWords: _esInWords,
);
String _esIsPremium(String f) => '$f con Premium';
String _esTrialLeft(int d) =>
    'Premium gratis por $d ${d == 1 ? 'día' : 'días'} más';
String _esTyped(String d) => 'Escrito: $d';
String _esInWords(int n) => n < 30
    ? const [
        'veintiuno',
        'veintidós',
        'veintitrés',
        'veinticuatro',
        'veinticinco',
        'veintiséis',
        'veintisiete',
        'veintiocho',
        'veintinueve',
      ][n - 21]
    : '${const ['treinta', 'cuarenta', 'cincuenta', 'sesenta', 'setenta', 'ochenta', 'noventa'][n ~/ 10 - 3]} y '
          '${const ['uno', 'dos', 'tres', 'cuatro', 'cinco', 'seis', 'siete', 'ocho', 'nueve'][n % 10 - 1]}';

const _pt = PaywallCopy(
  locale: Locale('pt', 'BR'),
  features: {
    PremiumFeature.voices: (
      'Todos os sons',
      'Desbloqueie os sons de todas as figurinhas: veículos, personagens, '
          'comida, esportes, natureza e mais.',
    ),
    PremiumFeature.videoExport: (
      'Exportar vídeo',
      'Transforme uma música em um vídeo para compartilhar.',
    ),
    PremiumFeature.midi: (
      'Teclados MIDI',
      'Toque e grave com um teclado ou controlador MIDI.',
    ),
    PremiumFeature.pencil: (
      'Pressão do Apple Pencil',
      'Pressione com mais força para notas mais fortes.',
    ),
    PremiumFeature.unlimitedSongs: (
      'Músicas ilimitadas',
      'Salve quantas músicas quiser (grátis: ${Access.freeSongLimit}).',
    ),
  },
  isPremium: _ptIsPremium,
  premiumTitle: 'Emojio Premium',
  oneTime:
      'Para adultos: um pagamento único, seu para sempre.\nSem assinatura.',
  getPremium: 'Obter Premium',
  restore: 'Restaurar compra',
  terms: 'Termos de uso',
  privacy: 'Política de privacidade',
  notNow: 'Agora não',
  tryAgain: 'Tentar de novo',
  storeUnavailable:
      'As compras não estão disponíveis no momento.\n'
      'Verifique sua conexão e tente de novo.',
  awaitingApproval:
      'Aguardando aprovação. O Premium é ativado sozinho assim que for '
      'aprovado.',
  paidNotUnlocked:
      'Seu pagamento foi feito, mas o Premium ainda não está ativo. Toque em '
      'Restaurar compra para ativar.',
  paidStillLocked:
      'Seu pagamento foi feito, mas o Premium ainda não foi ativado. Toque em '
      'Restaurar compra de novo em alguns minutos ou escreva para $_contact '
      'e nós ajudamos.',
  nothingToRestore:
      'Nenhuma compra anterior foi encontrada nesta conta da loja.',
  offline:
      'Não foi possível acessar a loja. Verifique sua conexão e tente de novo.',
  restoreOffline:
      'Não foi possível acessar a loja para procurar sua compra. Verifique '
      'sua conexão e toque em Restaurar compra de novo.',
  notAllowed:
      'As compras estão desativadas neste dispositivo. Um adulto pode mudar '
      'isso nos ajustes do dispositivo.',
  failed: 'A compra não foi concluída. Tente de novo.',
  restoreFailed: 'Não foi possível restaurar a compra. Tente de novo.',
  ownedTitle: 'Você tem o Premium',
  owned:
      'Obrigado por apoiar o Emojio! Todos os sons, a exportação de vídeo, '
      'MIDI, a pressão do Pencil e as músicas ilimitadas são seus para '
      'sempre.',
  ownedNoPencil:
      'Obrigado por apoiar o Emojio! Todos os sons, a exportação de vídeo, '
      'MIDI e as músicas ilimitadas são seus para sempre.',
  questions: 'Dúvidas? $_contact',
  done: 'Pronto',
  trialLeft: _ptTrialLeft,
  keepPremium: 'Manter Premium',
  trialOverTitle: 'Seus dias grátis de Premium acabaram',
  trialOverFree:
      'O Emojio continua grátis. Você mantém todo o compositor, os sons de '
      'rostos 😀, animais 🐾, música 🎵 e bateria 🥁, os links para '
      'compartilhar, a exportação em WAV e até ${Access.freeSongLimit} '
      'músicas salvas.',
  trialOverKept: 'As músicas que você já salvou ficam e continuam tocando.',
  trialOverPremium:
      'Mais sons, exportação de vídeo, MIDI e músicas ilimitadas fazem parte '
      'do Premium.',
  keepComposing: 'Continuar compondo',
  seePremium: 'Ver Premium',
  more: 'Mais',
  close: 'Fechar',
  gateTitle: 'Peça a um adulto',
  gateText: 'Adultos: digitem este número em algarismos para continuar.',
  gateWrong: 'Não é esse. Aqui está outro número.',
  gateGo: 'Seguir',
  gateDelete: 'Apagar o último algarismo',
  gateNothingTyped: 'Nada digitado ainda',
  gateTyped: _ptTyped,
  inWords: _ptInWords,
);
String _ptIsPremium(String f) => '$f com o Premium';
String _ptTrialLeft(int d) =>
    'Premium grátis por mais $d ${d == 1 ? 'dia' : 'dias'}';
String _ptTyped(String d) => 'Digitado: $d';
String _ptInWords(int n) =>
    '${const ['vinte', 'trinta', 'quarenta', 'cinquenta', 'sessenta', 'setenta', 'oitenta', 'noventa'][n ~/ 10 - 2]} e '
    '${const ['um', 'dois', 'três', 'quatro', 'cinco', 'seis', 'sete', 'oito', 'nove'][n % 10 - 1]}';

const _de = PaywallCopy(
  locale: Locale('de'),
  features: {
    PremiumFeature.voices: (
      'Alle Klänge',
      'Schalte die Klänge aller Sticker frei: Fahrzeuge, Figuren, Essen, '
          'Sport, Natur und mehr.',
    ),
    PremiumFeature.videoExport: (
      'Video-Export',
      'Mach aus einem Lied ein Video zum Teilen.',
    ),
    PremiumFeature.midi: (
      'MIDI-Keyboards',
      'Spiele und nimm auf mit einem MIDI-Keyboard oder -Controller.',
    ),
    PremiumFeature.pencil: (
      'Apple Pencil-Druck',
      'Drücke fester für lautere Noten.',
    ),
    PremiumFeature.unlimitedSongs: (
      'Unbegrenzt Lieder',
      'Speichere so viele Lieder, wie du willst (gratis: '
          '${Access.freeSongLimit}).',
    ),
  },
  isPremium: _deIsPremium,
  premiumTitle: 'Emojio Premium',
  oneTime: 'Für Erwachsene: einmal kaufen, für immer behalten.\nKein Abo.',
  getPremium: 'Premium holen',
  restore: 'Kauf wiederherstellen',
  terms: 'Nutzungsbedingungen',
  privacy: 'Datenschutz',
  notNow: 'Nicht jetzt',
  tryAgain: 'Erneut versuchen',
  storeUnavailable:
      'Käufe sind gerade nicht verfügbar.\n'
      'Prüfe deine Verbindung und versuche es noch einmal.',
  awaitingApproval:
      'Warten auf Genehmigung. Premium schaltet sich von selbst ein, sobald '
      'der Kauf genehmigt ist.',
  paidNotUnlocked:
      'Deine Zahlung ist durch, aber Premium ist noch nicht aktiv. Tippe auf '
      '„Kauf wiederherstellen“, um es einzuschalten.',
  paidStillLocked:
      'Deine Zahlung ist durch, aber Premium ist immer noch nicht aktiv. '
      'Tippe in ein paar Minuten noch einmal auf „Kauf wiederherstellen“ '
      'oder schreib an $_contact. Wir helfen dir.',
  nothingToRestore: 'Für dieses Store-Konto wurde kein früherer Kauf gefunden.',
  offline:
      'Der Store ist nicht erreichbar. Prüfe deine Verbindung und versuche es '
      'noch einmal.',
  restoreOffline:
      'Der Store ist nicht erreichbar, um nach deinem Kauf zu suchen. Prüfe '
      'deine Verbindung und tippe dann noch einmal auf „Kauf '
      'wiederherstellen“.',
  notAllowed:
      'Käufe sind auf diesem Gerät ausgeschaltet. Ein Erwachsener kann das in '
      'den Einstellungen des Geräts ändern.',
  failed: 'Das hat nicht geklappt. Bitte versuche es noch einmal.',
  restoreFailed:
      'Das Wiederherstellen hat nicht geklappt. Bitte versuche es noch '
      'einmal.',
  ownedTitle: 'Du hast Premium',
  owned:
      'Danke, dass du Emojio unterstützt! Alle Klänge, Video-Export, MIDI, '
      'Pencil-Druck und unbegrenzt Lieder gehören dir, für immer.',
  ownedNoPencil:
      'Danke, dass du Emojio unterstützt! Alle Klänge, Video-Export, MIDI und '
      'unbegrenzt Lieder gehören dir, für immer.',
  questions: 'Fragen? $_contact',
  done: 'Fertig',
  trialLeft: _deTrialLeft,
  keepPremium: 'Premium behalten',
  trialOverTitle: 'Deine Gratis-Tage mit Premium sind vorbei',
  trialOverFree:
      'Emojio bleibt kostenlos. Du behältst alles zum Komponieren, die Klänge '
      'für Gesichter 😀, Tiere 🐾, Musik 🎵 und Schlagzeug 🥁, Links zum '
      'Teilen, WAV-Export und bis zu ${Access.freeSongLimit} gespeicherte '
      'Lieder.',
  trialOverKept:
      'Schon gespeicherte Lieder bleiben da und lassen sich weiter abspielen.',
  trialOverPremium:
      'Mehr Klänge, Video-Export, MIDI und unbegrenzt Lieder gehören zu '
      'Premium.',
  keepComposing: 'Weiter komponieren',
  seePremium: 'Premium ansehen',
  more: 'Mehr',
  close: 'Schließen',
  gateTitle: 'Frag einen Erwachsenen',
  gateText: 'Für Erwachsene: Gib diese Zahl in Ziffern ein.',
  gateWrong: 'Das stimmt nicht. Hier ist eine neue Zahl.',
  gateGo: 'Weiter',
  gateDelete: 'Letzte Ziffer löschen',
  gateNothingTyped: 'Noch nichts eingegeben',
  gateTyped: _deTyped,
  inWords: _deInWords,
);
String _deIsPremium(String f) => '$f mit Premium';
String _deTrialLeft(int d) =>
    'Premium noch $d ${d == 1 ? 'Tag' : 'Tage'} gratis';
String _deTyped(String d) => 'Eingegeben: $d';
String _deInWords(int n) =>
    '${const ['ein', 'zwei', 'drei', 'vier', 'fünf', 'sechs', 'sieben', 'acht', 'neun'][n % 10 - 1]}und'
    '${const ['zwanzig', 'dreißig', 'vierzig', 'fünfzig', 'sechzig', 'siebzig', 'achtzig', 'neunzig'][n ~/ 10 - 2]}';

const _fr = PaywallCopy(
  locale: Locale('fr'),
  features: {
    PremiumFeature.voices: (
      'Tous les sons',
      'Débloque les sons de tous les stickers\u00a0: véhicules, personnages, '
          'nourriture, sports, nature et plus encore.',
    ),
    PremiumFeature.videoExport: (
      'Export vidéo',
      'Transforme une chanson en vidéo à partager.',
    ),
    PremiumFeature.midi: (
      'Claviers MIDI',
      'Joue et enregistre avec un clavier ou un contrôleur MIDI.',
    ),
    PremiumFeature.pencil: (
      "Pression de l'Apple Pencil",
      'Appuie plus fort pour des notes plus fortes.',
    ),
    PremiumFeature.unlimitedSongs: (
      'Chansons illimitées',
      'Enregistre autant de chansons que tu veux (gratuit\u00a0: '
          '${Access.freeSongLimit}).',
    ),
  },
  isPremium: _frIsPremium,
  premiumTitle: 'Emojio Premium',
  oneTime:
      'Pour les adultes\u00a0: un seul achat, à toi pour toujours.\n'
      'Sans abonnement.',
  getPremium: 'Obtenir Premium',
  restore: "Restaurer l'achat",
  terms: "Conditions d'utilisation",
  privacy: 'Confidentialité',
  notNow: 'Pas maintenant',
  tryAgain: 'Réessayer',
  storeUnavailable:
      'Les achats ne sont pas disponibles pour le moment.\n'
      'Vérifie ta connexion et réessaie.',
  awaitingApproval:
      "En attente d'approbation. Premium s'activera tout seul dès que l'achat "
      'sera approuvé.',
  paidNotUnlocked:
      "Ton paiement est passé, mais Premium n'est pas encore activé. Touche "
      "«\u00a0Restaurer l'achat\u00a0» pour l'activer.",
  paidStillLocked:
      "Ton paiement est passé, mais Premium n'est toujours pas activé. "
      "Touche encore «\u00a0Restaurer l'achat\u00a0» dans quelques minutes, "
      "ou écris à $_contact et on t'aidera.",
  nothingToRestore:
      "Aucun achat précédent n'a été trouvé pour ce compte de la boutique.",
  offline:
      'Impossible de joindre la boutique. Vérifie ta connexion et réessaie.',
  restoreOffline:
      'Impossible de joindre la boutique pour chercher ton achat. Vérifie ta '
      "connexion, puis touche encore «\u00a0Restaurer l'achat\u00a0».",
  notAllowed:
      'Les achats sont désactivés sur cet appareil. Un adulte peut changer '
      "cela dans les réglages de l'appareil.",
  failed: "L'achat n'a pas abouti. Réessaie.",
  restoreFailed: "La restauration n'a pas abouti. Réessaie.",
  ownedTitle: 'Tu as Premium',
  owned:
      "Merci de soutenir Emojio\u00a0! Tous les sons, l'export vidéo, le MIDI, "
      'la pression du Pencil et les chansons illimitées sont à toi, pour '
      'toujours.',
  ownedNoPencil:
      "Merci de soutenir Emojio\u00a0! Tous les sons, l'export vidéo, le MIDI "
      'et les chansons illimitées sont à toi, pour toujours.',
  questions: 'Des questions\u00a0? $_contact',
  done: 'OK',
  trialLeft: _frTrialLeft,
  keepPremium: 'Garder Premium',
  trialOverTitle: 'Tes jours gratuits de Premium sont terminés',
  trialOverFree:
      'Emojio reste gratuit. Tu gardes tout le compositeur, les sons des '
      'visages 😀, des animaux 🐾, de la musique 🎵 et de la batterie 🥁, les '
      "liens de partage, l'export WAV et jusqu'à ${Access.freeSongLimit} "
      'chansons enregistrées.',
  trialOverKept:
      'Les chansons déjà enregistrées restent là et se jouent toujours.',
  trialOverPremium:
      "Plus de sons, l'export vidéo, le MIDI et les chansons illimitées font "
      'partie de Premium.',
  keepComposing: 'Continuer à composer',
  seePremium: 'Voir Premium',
  more: 'Plus',
  close: 'Fermer',
  gateTitle: 'Demande à un adulte',
  gateText:
      'Pour les adultes\u00a0: tape ce nombre en chiffres pour continuer.',
  gateWrong: "Ce n'est pas ça. Voici un autre nombre.",
  gateGo: 'Valider',
  gateDelete: 'Effacer le dernier chiffre',
  gateNothingTyped: "Rien de saisi pour l'instant",
  gateTyped: _frTyped,
  inWords: _frInWords,
);
String _frIsPremium(String f) => '$f avec Premium';
String _frTrialLeft(int d) =>
    'Premium gratuit encore $d ${d == 1 ? 'jour' : 'jours'}';
String _frTyped(String d) => 'Saisi\u00a0: $d';

/// 71 to 79 and 91 to 99 count on from sixty and eighty; "et" joins 21 to 71.
String _frInWords(int n) {
  final ten = n ~/ 10;
  final teens = ten == 7 || ten == 9;
  final one = (teens
      ? const [
          'onze',
          'douze',
          'treize',
          'quatorze',
          'quinze',
          'seize',
          'dix-sept',
          'dix-huit',
          'dix-neuf',
        ]
      : const [
          'un',
          'deux',
          'trois',
          'quatre',
          'cinq',
          'six',
          'sept',
          'huit',
          'neuf',
        ])[n % 10 - 1];
  final tens = const [
    'vingt',
    'trente',
    'quarante',
    'cinquante',
    'soixante',
    'soixante',
    'quatre-vingt',
    'quatre-vingt',
  ][ten - 2];
  return n % 10 == 1 && ten < 8 ? '$tens et $one' : '$tens-$one';
}

const _ja = PaywallCopy(
  locale: Locale('ja'),
  features: {
    PremiumFeature.voices: (
      'すべてのサウンド',
      '乗り物、キャラクター、食べ物、スポーツ、自然など、すべてのスタンプの音が使えます。',
    ),
    PremiumFeature.videoExport: ('動画の書き出し', '曲を動画にしてシェアできます。'),
    PremiumFeature.midi: ('MIDIキーボード', 'MIDIキーボードやコントローラーで演奏・録音できます。'),
    PremiumFeature.pencil: ('Apple Pencilの筆圧', '強く押すほど大きな音になります。'),
    PremiumFeature.unlimitedSongs: (
      '曲の保存が無制限',
      '好きなだけ曲を保存できます（無料版は${Access.freeSongLimit}曲まで）。',
    ),
  },
  isPremium: _jaIsPremium,
  premiumTitle: 'Emojio Premium',
  oneTime: '保護者の方へ：一度のお支払いでずっと使えます。\nサブスクリプションではありません。',
  getPremium: 'Premiumを購入',
  restore: '購入を復元',
  terms: '利用規約',
  privacy: 'プライバシーポリシー',
  notNow: '今はしない',
  tryAgain: 'もう一度試す',
  storeUnavailable: '現在、購入できません。\n接続を確認して、もう一度お試しください。',
  awaitingApproval: '承認を待っています。承認されると、Premiumが自動的に有効になります。',
  paidNotUnlocked: 'お支払いは完了しましたが、Premiumがまだ有効になっていません。「購入を復元」をタップして有効にしてください。',
  paidStillLocked:
      'お支払いは完了しましたが、Premiumがまだ有効になっていません。数分後にもう一度「購入を復元」をタップするか、$_contact までご連絡ください。',
  nothingToRestore: 'このストアアカウントには以前の購入が見つかりませんでした。',
  offline: 'ストアに接続できませんでした。接続を確認して、もう一度お試しください。',
  restoreOffline: 'ストアに接続できず、購入を確認できませんでした。接続を確認して、もう一度「購入を復元」をタップしてください。',
  notAllowed: 'このデバイスでは購入がオフになっています。保護者の方がデバイスの設定で変更できます。',
  failed: '購入を完了できませんでした。もう一度お試しください。',
  restoreFailed: '購入を復元できませんでした。もう一度お試しください。',
  ownedTitle: 'Premiumをご利用中です',
  owned:
      'Emojioを応援していただきありがとうございます！すべてのサウンド、動画の書き出し、MIDI、Pencilの筆圧、無制限の曲の保存を、これからもずっとお使いいただけます。',
  ownedNoPencil:
      'Emojioを応援していただきありがとうございます！すべてのサウンド、動画の書き出し、MIDI、無制限の曲の保存を、これからもずっとお使いいただけます。',
  questions: 'ご質問はこちら：$_contact',
  done: '完了',
  trialLeft: _jaTrialLeft,
  keepPremium: 'Premiumを続ける',
  trialOverTitle: 'Premiumの無料期間が終わりました',
  trialOverFree:
      'Emojioはこれからも無料で使えます。作曲機能のすべて、顔😀・動物🐾・音楽🎵・ドラム🥁のサウンド、共有リンク、WAVの書き出し、${Access.freeSongLimit}曲までの保存はそのままです。',
  trialOverKept: '保存済みの曲はそのまま残り、再生もできます。',
  trialOverPremium: 'その他のサウンド、動画の書き出し、MIDI、無制限の曲の保存はPremiumの機能です。',
  keepComposing: '作曲を続ける',
  seePremium: 'Premiumを見る',
  more: 'その他',
  close: '閉じる',
  gateTitle: 'おうちの人にきいてね',
  gateText: '保護者の方へ：この数を数字で入力してください。',
  gateWrong: '数が違います。新しい数を入力してください。',
  gateGo: '進む',
  gateDelete: '最後の数字を消す',
  gateNothingTyped: 'まだ入力されていません',
  gateTyped: _jaTyped,
  inWords: _jaInWords,
);
String _jaIsPremium(String f) => '$fはPremiumの機能です';
String _jaTrialLeft(int d) => 'Premium無料期間：あと$d日';
String _jaTyped(String d) => '入力：$d';
String _jaInWords(int n) =>
    '${'二三四五六七八九'[n ~/ 10 - 2]}十${'一二三四五六七八九'[n % 10 - 1]}';

const _ko = PaywallCopy(
  locale: Locale('ko'),
  features: {
    PremiumFeature.voices: (
      '모든 소리',
      '탈것, 캐릭터, 음식, 스포츠, 자연 등 모든 스티커의 소리를 사용할 수 있어요.',
    ),
    PremiumFeature.videoExport: ('동영상 내보내기', '노래를 동영상으로 만들어 공유하세요.'),
    PremiumFeature.midi: ('MIDI 키보드', 'MIDI 키보드나 컨트롤러로 연주하고 녹음하세요.'),
    PremiumFeature.pencil: ('Apple Pencil 필압', '세게 누를수록 소리가 커져요.'),
    PremiumFeature.unlimitedSongs: (
      '노래 무제한 저장',
      '원하는 만큼 노래를 저장하세요(무료는 ${Access.freeSongLimit}곡).',
    ),
  },
  isPremium: _koIsPremium,
  premiumTitle: 'Emojio Premium',
  oneTime: '보호자께: 한 번만 결제하면 계속 사용할 수 있어요.\n구독이 아닙니다.',
  getPremium: 'Premium 구매',
  restore: '구매 복원',
  terms: '이용 약관',
  privacy: '개인정보 처리방침',
  notNow: '나중에',
  tryAgain: '다시 시도',
  storeUnavailable: '지금은 구매할 수 없어요.\n연결을 확인하고 다시 시도해 주세요.',
  awaitingApproval: '승인을 기다리고 있어요. 승인되면 Premium이 자동으로 켜져요.',
  paidNotUnlocked: '결제는 완료되었지만 Premium이 아직 켜지지 않았어요. ‘구매 복원’을 눌러 켜 주세요.',
  paidStillLocked:
      '결제는 완료되었지만 Premium이 아직 켜지지 않았어요. 몇 분 뒤에 ‘구매 복원’을 다시 누르거나 $_contact 로 메일을 보내 주시면 도와드릴게요.',
  nothingToRestore: '이 스토어 계정에서 이전 구매를 찾지 못했어요.',
  offline: '스토어에 연결할 수 없어요. 연결을 확인하고 다시 시도해 주세요.',
  restoreOffline:
      '스토어에 연결할 수 없어 구매 내역을 확인하지 못했어요. 연결을 확인하고 ‘구매 복원’을 다시 눌러 주세요.',
  notAllowed: '이 기기에서는 구매가 꺼져 있어요. 보호자가 기기 설정에서 바꿀 수 있어요.',
  failed: '구매가 완료되지 않았어요. 다시 시도해 주세요.',
  restoreFailed: '구매를 복원하지 못했어요. 다시 시도해 주세요.',
  ownedTitle: 'Premium 이용 중',
  owned:
      'Emojio를 응원해 주셔서 감사합니다! 모든 소리, 동영상 내보내기, MIDI, Pencil 필압, 노래 무제한 저장을 계속 사용할 수 있어요.',
  ownedNoPencil:
      'Emojio를 응원해 주셔서 감사합니다! 모든 소리, 동영상 내보내기, MIDI, 노래 무제한 저장을 계속 사용할 수 있어요.',
  questions: '문의: $_contact',
  done: '완료',
  trialLeft: _koTrialLeft,
  keepPremium: 'Premium 유지',
  trialOverTitle: 'Premium 무료 기간이 끝났어요',
  trialOverFree:
      'Emojio는 계속 무료로 쓸 수 있어요. 작곡 기능 전체, 얼굴 😀, 동물 🐾, 음악 🎵, 드럼 🥁 소리, 공유 링크, WAV 내보내기, 최대 ${Access.freeSongLimit}곡 저장은 그대로예요.',
  trialOverKept: '이미 저장한 노래는 그대로 남아 있고 계속 재생할 수 있어요.',
  trialOverPremium: '더 많은 소리, 동영상 내보내기, MIDI, 노래 무제한 저장은 Premium 기능이에요.',
  keepComposing: '계속 작곡하기',
  seePremium: 'Premium 보기',
  more: '더보기',
  close: '닫기',
  gateTitle: '어른에게 물어보세요',
  gateText: '보호자께: 계속하려면 이 수를 숫자로 입력해 주세요.',
  gateWrong: '맞지 않아요. 새로운 수를 입력해 주세요.',
  gateGo: '계속',
  gateDelete: '마지막 숫자 지우기',
  gateNothingTyped: '아직 입력하지 않았어요',
  gateTyped: _koTyped,
  inWords: _koInWords,
);
String _koIsPremium(String f) => '$f: Premium 기능';
String _koTrialLeft(int d) => 'Premium 무료 $d일 남음';
String _koTyped(String d) => '입력: $d';
String _koInWords(int n) =>
    '${'이삼사오육칠팔구'[n ~/ 10 - 2]}십${'일이삼사오육칠팔구'[n % 10 - 1]}';
