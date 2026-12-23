import 'dart:ui' show FontFeature;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Allo est sombre par choix : on appelle en poche, la nuit, sur écran OLED,
/// et la voix est une matière intime. Toutes les valeurs esthétiques de
/// l'application vivent dans ce fichier.

extension AlloColorX on Color {
  /// Applique une opacité sans changer la teinte (0.0 à 1.0).
  Color fade(double opacity) =>
      withAlpha((opacity.clamp(0.0, 1.0) * 255).round());
}

/// Palette restreinte : un fond chaud, un ivoire, un ambre, un vert-de-gris,
/// une garance. Contrastes mesurés pour du texte 15 px et plus.
abstract final class AlloColors {
  /// Fond de l'application.
  static const Color ink = Color(0xFF100F0D);

  /// Surface principale (dialogues, zones relevées).
  static const Color charcoal = Color(0xFF181613);

  /// Surface relevée ou état désactivé.
  static const Color ash = Color(0xFF24211C);

  /// Filet décoratif (séparations).
  static const Color line = Color(0xFF38332B);

  /// Filet de contrôle, contraste 3:1 minimum avec le fond.
  static const Color lineStrong = Color(0xFF6F685B);

  /// Texte principal et voix originale.
  static const Color bone = Color(0xFFF2EBDD);

  /// Texte secondaire.
  static const Color stone = Color(0xFFB9B0A0);

  /// Texte tertiaire (contraste ≥ 4,5:1 sur l'encre et le fusain).
  static const Color mist = Color(0xFF8C8475);

  /// Action principale et voix traduite.
  static const Color amber = Color(0xFFF2A65A);

  /// États prêt, validé, connecté.
  static const Color verdigris = Color(0xFF7CCFB4);

  /// Raccrocher, refuser (fond de bouton, texte clair dessus ≥ 4,5:1).
  static const Color madder = Color(0xFFB8321F);

  /// Texte et filets d'erreur sur fond sombre.
  static const Color madderSoft = Color(0xFFF29A8A);
}

/// Échelle d'espacement (multiples de 4).
abstract final class AlloSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double huge = 48;
  static const double giant = 64;

  /// Marge horizontale des écrans.
  static const double gutter = 24;

  /// Cible tactile minimale (Android 48 dp, iOS 44 pt).
  static const double touch = 48;

  /// Diamètre des commandes d'appel.
  static const double control = 64;
}

abstract final class AlloRadius {
  static const double sm = 6;
  static const double md = 14;
  static const double pill = 999;
}

abstract final class AlloShadows {
  /// Seule ombre de l'application : un léger décollement pour les dialogues.
  static const List<BoxShadow> lift = [
    BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 10)),
  ];
}

abstract final class AlloMotion {
  static const Duration instant = Duration(milliseconds: 90);
  static const Duration quick = Duration(milliseconds: 160);
  static const Duration base = Duration(milliseconds: 280);
  static const Duration slow = Duration(milliseconds: 460);
  static const Duration entrance = Duration(milliseconds: 900);
  static const Duration pulse = Duration(milliseconds: 2800);
  static const Duration crossing = Duration(milliseconds: 1600);
  static const Duration stagger = Duration(milliseconds: 40);
  static const Duration tab = Duration(milliseconds: 300);

  static const Curve standard = Curves.easeOutCubic;
  static const Curve emphasized = Cubic(0.2, 0.0, 0.0, 1.0);
  static const Curve exit = Curves.easeInCubic;
}

/// Hiérarchie typographique : Fraunces pour ce qui se lit comme un texte
/// (titres, noms, phrases guidées), Hanken Grotesk pour l'interface.
/// Étiquettes en casse normale, sans espacement forcé.
abstract final class AlloText {
  /// Désactivé dans les tests pour éviter tout chargement réseau.
  static bool useGoogleFonts = true;

  static TextStyle _resolve(String family, TextStyle base) =>
      useGoogleFonts ? GoogleFonts.getFont(family, textStyle: base) : base;

  static TextStyle _serif(
    double size, {
    FontWeight weight = FontWeight.w300,
    double height = 1.1,
    double spacing = 0,
  }) =>
      _resolve(
        'Fraunces',
        TextStyle(
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: spacing,
          color: AlloColors.bone,
        ),
      );

  static TextStyle _sans(
    double size, {
    FontWeight weight = FontWeight.w400,
    double height = 1.4,
    double spacing = 0,
    bool tabular = false,
  }) =>
      _resolve(
        'Hanken Grotesk',
        TextStyle(
          fontSize: size,
          fontWeight: weight,
          height: height,
          letterSpacing: spacing,
          color: AlloColors.bone,
          fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
        ),
      );

  /// Nom de marque, titre d'accueil.
  static TextStyle get hero => _serif(48, height: 1.0, spacing: -0.8);

  /// Titre d'écran, nom de l'appelant.
  static TextStyle get display => _serif(34, height: 1.08, spacing: -0.4);

  /// Sous-titre éditorial.
  static TextStyle get title =>
      _serif(24, weight: FontWeight.w400, height: 1.2);

  /// Phrase à lire à voix haute, aperçu vocal.
  static TextStyle get quote => _serif(24, height: 1.3);

  static TextStyle get heading =>
      _sans(18, weight: FontWeight.w600, height: 1.3);
  static TextStyle get bodyLarge => _sans(17, height: 1.45);
  static TextStyle get body => _sans(15, height: 1.5);
  static TextStyle get label =>
      _sans(13, weight: FontWeight.w500, height: 1.3);
  static TextStyle get caption => _sans(12, height: 1.3);
  static TextStyle get button =>
      _sans(16, weight: FontWeight.w600, height: 1.2);

  /// Chronomètre d'appel (chiffres tabulaires : pas de tremblement).
  static TextStyle get timer =>
      _sans(17, weight: FontWeight.w500, height: 1.2, tabular: true);

  /// Chronomètre d'enregistrement.
  static TextStyle get timerDisplay => _sans(
        44,
        weight: FontWeight.w300,
        height: 1.0,
        spacing: -0.5,
        tabular: true,
      );

  /// Corps de message dans une bulle.
  static TextStyle get chatBody => _sans(16, height: 1.4);

  /// Nom d'un contact dans une liste.
  static TextStyle get listTitle =>
      _serif(20, weight: FontWeight.w400, height: 1.2);

  /// Titre de section dans une liste.
  static TextStyle get sectionTitle =>
      _sans(13, weight: FontWeight.w600, height: 1.3);

  /// Horodatage en chiffres tabulaires (listes, bulles).
  static TextStyle get stamp => _sans(12, height: 1.3, tabular: true);
}

/// Dimensions des composants du chat. Aucune dimension n'est écrite en dur
/// dans les écrans.
abstract final class AlloSize {
  static const double avatarSm = 36;
  static const double avatarMd = 48;
  static const double avatarLg = 88;
  static const double navBarHeight = 64;
  static const double listItemMin = 72;
  static const double composerMin = 52;
  static const double playButton = 44;
  static const double waveformHeight = 36;
  static const double waveformBar = 2.5;
  static const double waveformGap = 2.5;
  static const double bubbleRadius = 18;

  /// Rayon du coin carré, tourné vers l'émetteur.
  static const double bubbleCorner = 4;
  static const double bubbleMaxWidthFactor = 0.8;
  static const double badge = 20;
}

/// Couleurs des messages et des états audio. Aucune nouvelle teinte : tout
/// dérive de [AlloColors].
abstract final class AlloChatColors {
  /// Message envoyé : « papier » ivoire.
  static const Color sentFill = AlloColors.bone;
  static const Color sentText = AlloColors.ink;

  /// Texte secondaire sur fond ivoire (contraste ≥ 4,5:1).
  static const Color sentMeta = Color(0xFF5C564B);

  /// Message reçu : fusain avec filet.
  static const Color receivedFill = AlloColors.charcoal;
  static const Color receivedBorder = AlloColors.line;
  static const Color receivedText = AlloColors.bone;

  /// Panneau de note vocale (toujours sombre pour garder lisibles les
  /// couleurs audio).
  static const Color voiceFill = AlloColors.charcoal;
  static const Color voiceBorder = AlloColors.line;
  static const Color voiceBorderSent = AlloColors.lineStrong;

  /// Voix originale (ce qui a été dit) et voix traduite (ce que vous entendez).
  static const Color originalVoice = AlloColors.bone;
  static const Color translatedVoice = AlloColors.amber;

  static const Color online = AlloColors.verdigris;
  static const Color offline = AlloColors.mist;
  static const Color unread = AlloColors.amber;
  static const Color receiptRead = AlloColors.verdigris;
  static const Color failure = AlloColors.madderSoft;

  /// Accusé « lu » et échec sur fond ivoire (contraste ≥ 4,5:1).
  static const Color receiptReadOnPaper = Color(0xFF28695A);
  static const Color failureOnPaper = AlloColors.madder;
}

abstract final class AlloTheme {
  static ThemeData build() {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: AlloColors.amber,
      onPrimary: AlloColors.ink,
      secondary: AlloColors.verdigris,
      onSecondary: AlloColors.ink,
      error: AlloColors.madderSoft,
      onError: AlloColors.ink,
      surface: AlloColors.charcoal,
      onSurface: AlloColors.bone,
      outline: AlloColors.lineStrong,
      outlineVariant: AlloColors.line,
    );

    final textTheme = TextTheme(
      displayLarge: AlloText.hero,
      displayMedium: AlloText.display,
      titleLarge: AlloText.title,
      titleMedium: AlloText.heading,
      bodyLarge: AlloText.bodyLarge,
      bodyMedium: AlloText.body,
      bodySmall: AlloText.caption,
      labelLarge: AlloText.button,
      labelMedium: AlloText.label,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: AlloColors.ink,
      canvasColor: AlloColors.ink,
      textTheme: textTheme,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      dividerColor: AlloColors.line,
      dividerTheme: const DividerThemeData(
        color: AlloColors.line,
        thickness: 1,
        space: 1,
      ),
      iconTheme: const IconThemeData(color: AlloColors.bone, size: 24),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: AlloColors.ash,
        contentTextStyle: AlloText.body,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AlloRadius.md),
        ),
      ),
    );
  }
}
