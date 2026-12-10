import 'package:flutter/material.dart';

/// FoodLink Donor design tokens ("Warm Rescue").
///
/// Forest green carries trust and primary actions, fresh green marks
/// success, warm ivory is the canvas and soft gold is reserved for small
/// highlights. Text colours are chosen to clear WCAG AA on both the
/// canvas and white surfaces: [muted] is intentionally a little darker
/// than a pale gray so secondary text stays readable (>= 4.5:1).
///
/// These tokens are scoped to the Donor experience and the shared entry
/// screens through [DonorTheme]; the NGO and Admin modules keep their own
/// styling, so nothing here changes their appearance.
class DonorColors {
  DonorColors._();

  static const Color primary = Color(0xFF176B45);
  static const Color primaryDark = Color(0xFF0F4A30);
  static const Color deep = Color(0xFF0B3323);
  static const Color secondary = Color(0xFF36A66A);
  static const Color primarySoft = Color(0xFFE6F2EA);

  static const Color background = Color(0xFFF8F8F2);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceAlt = Color(0xFFF1F3EC);
  static const Color line = Color(0xFFE3E7DE);

  static const Color ink = Color(0xFF202A25);
  static const Color muted = Color(0xFF5F6B65);
  static const Color subtle = Color(0xFF8B9590);

  static const Color accent = Color(0xFFE8B85C);
  static const Color accentSoft = Color(0xFFFBF1DC);
  static const Color accentInk = Color(0xFF7A5410);

  static const Color danger = Color(0xFFB42318);
  static const Color dangerSoft = Color(0xFFFDECEA);
  static const Color warning = Color(0xFFB54708);
  static const Color warningSoft = Color(0xFFFEF0E1);
  static const Color info = Color(0xFF1D4ED8);
  static const Color infoSoft = Color(0xFFE8EEFD);
  static const Color violet = Color(0xFF6D28D9);
  static const Color violetSoft = Color(0xFFF1EAFE);
  static const Color teal = Color(0xFF0F766E);
  static const Color tealSoft = Color(0xFFE1F4F1);
  static const Color neutral = Color(0xFF5B6560);
  static const Color neutralSoft = Color(0xFFEEF0EC);
}

/// Spacing scale (4-based) and shared layout constants.
class DonorSpace {
  DonorSpace._();

  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;

  /// Horizontal screen padding used by every donor screen.
  static const double page = 20;

  /// Content is centred and capped at this width on tablets / web.
  static const double maxContentWidth = 640;

  /// Minimum height of primary and secondary buttons (>= 48 touch target).
  static const double buttonHeight = 52;
}

/// Corner radii: controls 14, inner cards 16, cards 20, chips are pills.
class DonorRadius {
  DonorRadius._();

  static const double control = 14;
  static const double inner = 16;
  static const double card = 20;
  static const double pill = 999;
}

/// Soft, layered elevation used for cards and the hero.
class DonorShadows {
  DonorShadows._();

  static const List<BoxShadow> card = [
    BoxShadow(color: Color(0x0A10281C), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(
      color: Color(0x1410281C),
      blurRadius: 24,
      spreadRadius: -12,
      offset: Offset(0, 10),
    ),
  ];

  static const List<BoxShadow> raised = [
    BoxShadow(
      color: Color(0x33176B45),
      blurRadius: 24,
      spreadRadius: -10,
      offset: Offset(0, 12),
    ),
  ];
}

/// Motion tokens for the Warm Rescue design system (NFR-01, NFR-11).
///
/// Every value matches a duration or curve already used by the Donor
/// widgets, so adopting the tokens changes nothing visible. Motion is
/// short (120–650 ms), only confirms or explains a change of state, and
/// never holds back information.
///
/// Reduced motion: when the platform asks for animations to be disabled
/// (Android "Remove animations", iOS "Reduce Motion", surfaced by Flutter
/// as [MediaQueryData.disableAnimations]), [duration] returns
/// [Duration.zero], so implicit animations jump straight to their final
/// state. Always resolve durations through [duration] in widgets; the raw
/// constants are for tests and documentation.
class DonorMotion {
  DonorMotion._();

  /// Press-down feedback on a tappable item.
  static const Duration press = Duration(milliseconds: 120);

  /// Small scale changes on hover / press of a prominent button.
  static const Duration quick = Duration(milliseconds: 160);

  /// Icon swaps and small colour or shape changes.
  static const Duration fast = Duration(milliseconds: 200);

  /// Selection changes (bottom navigation destination).
  static const Duration standard = Duration(milliseconds: 260);

  /// Progress-step changes.
  static const Duration emphasis = Duration(milliseconds: 350);

  /// Count-up of a statistic.
  static const Duration count = Duration(milliseconds: 500);

  /// Fill of the safe-use deadline ring.
  static const Duration progress = Duration(milliseconds: 650);

  /// Default deceleration curve for things settling into place.
  static const Curve standardCurve = Curves.easeOutCubic;

  /// Short, simple ease for press feedback and small changes.
  static const Curve easeOut = Curves.easeOut;

  /// Slight overshoot for playful confirmation (icon bounce, button scale).
  static const Curve overshoot = Curves.easeOutBack;

  /// Whether the platform has asked for reduced motion. Safe to call
  /// where no [MediaQuery] is present (returns false).
  static bool reduceMotion(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  /// [base] normally, or [Duration.zero] when motion should be reduced.
  static Duration duration(BuildContext context, Duration base) =>
      reduceMotion(context) ? Duration.zero : base;
}

/// Applies the Donor theme to [child].
///
/// Dialogs, date / time pickers and snack bars opened from inside the
/// child capture this theme automatically, so they match too.
class DonorTheme extends StatelessWidget {
  const DonorTheme({super.key, required this.child});

  final Widget child;

  static final ThemeData data = _build();

  static ThemeData _build() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: DonorColors.primary,
          brightness: Brightness.light,
        ).copyWith(
          primary: DonorColors.primary,
          onPrimary: Colors.white,
          primaryContainer: DonorColors.primarySoft,
          onPrimaryContainer: DonorColors.primaryDark,
          secondary: DonorColors.secondary,
          onSecondary: Colors.white,
          tertiary: DonorColors.accent,
          surface: DonorColors.surface,
          onSurface: DonorColors.ink,
          onSurfaceVariant: DonorColors.muted,
          surfaceContainerHighest: DonorColors.surfaceAlt,
          outline: DonorColors.line,
          outlineVariant: DonorColors.line,
          error: DonorColors.danger,
        );

    final base = ThemeData(useMaterial3: true, colorScheme: scheme);
    // Styles are derived from the platform typography (copyWith) so the
    // platform font family (Roboto on Android) is kept.
    final t = base.textTheme.apply(
      bodyColor: DonorColors.ink,
      displayColor: DonorColors.ink,
    );
    final text = t.copyWith(
      headlineMedium: t.headlineMedium!.copyWith(
        fontSize: 28,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.6,
        height: 1.15,
        color: DonorColors.ink,
      ),
      headlineSmall: t.headlineSmall!.copyWith(
        fontSize: 23,
        fontWeight: FontWeight.w800,
        letterSpacing: -0.4,
        height: 1.2,
        color: DonorColors.ink,
      ),
      titleLarge: t.titleLarge!.copyWith(
        fontSize: 19,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: DonorColors.ink,
      ),
      titleMedium: t.titleMedium!.copyWith(
        fontSize: 16,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.1,
        color: DonorColors.ink,
      ),
      titleSmall: t.titleSmall!.copyWith(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        color: DonorColors.ink,
      ),
      bodyLarge: t.bodyLarge!.copyWith(
        fontSize: 15.5,
        height: 1.45,
        color: DonorColors.ink,
      ),
      bodyMedium: t.bodyMedium!.copyWith(
        fontSize: 14,
        height: 1.45,
        color: DonorColors.ink,
      ),
      bodySmall: t.bodySmall!.copyWith(
        fontSize: 12.5,
        height: 1.4,
        color: DonorColors.muted,
      ),
      labelLarge: t.labelLarge!.copyWith(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
      ),
    );

    final controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(DonorRadius.control),
    );
    OutlineInputBorder border(Color color, [double width = 1]) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(DonorRadius.control),
          borderSide: BorderSide(color: color, width: width),
        );

    return base.copyWith(
      scaffoldBackgroundColor: DonorColors.background,
      textTheme: text,
      splashFactory: InkSparkle.splashFactory,
      appBarTheme: AppBarTheme(
        backgroundColor: DonorColors.background,
        surfaceTintColor: Colors.transparent,
        foregroundColor: DonorColors.ink,
        elevation: 0,
        scrolledUnderElevation: 0.5,
        centerTitle: false,
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: CardThemeData(
        color: DonorColors.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          side: const BorderSide(color: DonorColors.line),
          borderRadius: BorderRadius.circular(DonorRadius.card),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: DonorColors.surface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        labelStyle: const TextStyle(color: DonorColors.muted),
        floatingLabelStyle: const TextStyle(
          color: DonorColors.primary,
          fontWeight: FontWeight.w600,
        ),
        hintStyle: const TextStyle(color: DonorColors.subtle),
        helperStyle: const TextStyle(color: DonorColors.muted),
        prefixIconColor: DonorColors.muted,
        suffixIconColor: DonorColors.muted,
        errorMaxLines: 3,
        border: border(DonorColors.line),
        enabledBorder: border(DonorColors.line),
        disabledBorder: border(DonorColors.line),
        focusedBorder: border(DonorColors.primary, 1.6),
        errorBorder: border(DonorColors.danger),
        focusedErrorBorder: border(DonorColors.danger, 1.6),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, DonorSpace.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 20),
          backgroundColor: DonorColors.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: DonorColors.line,
          disabledForegroundColor: DonorColors.muted,
          textStyle: text.labelLarge,
          shape: controlShape,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, DonorSpace.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          foregroundColor: DonorColors.primary,
          backgroundColor: DonorColors.surface,
          side: const BorderSide(color: DonorColors.line, width: 1.4),
          textStyle: text.labelLarge,
          shape: controlShape,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 44),
          foregroundColor: DonorColors.primary,
          textStyle: text.labelLarge,
          shape: controlShape,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: DonorColors.primary,
        foregroundColor: Colors.white,
        elevation: 3,
        highlightElevation: 4,
        extendedTextStyle: text.labelLarge,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DonorRadius.inner),
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: DonorColors.surface,
        selectedColor: DonorColors.primarySoft,
        side: const BorderSide(color: DonorColors.line),
        labelStyle: text.labelLarge?.copyWith(
          fontSize: 13.5,
          color: DonorColors.ink,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DonorRadius.pill),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        showCheckmark: false,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          backgroundColor: DonorColors.surface,
          selectedBackgroundColor: DonorColors.primarySoft,
          selectedForegroundColor: DonorColors.primaryDark,
          foregroundColor: DonorColors.muted,
          side: const BorderSide(color: DonorColors.line),
          minimumSize: const Size(0, 46),
          textStyle: text.labelLarge?.copyWith(fontSize: 14),
        ),
      ),
      dividerTheme: const DividerThemeData(
        color: DonorColors.line,
        thickness: 1,
        space: 1,
      ),
      listTileTheme: const ListTileThemeData(
        iconColor: DonorColors.primary,
        contentPadding: EdgeInsets.symmetric(horizontal: 16),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: DonorColors.deep,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: Colors.white,
          height: 1.35,
        ),
        actionTextColor: DonorColors.accent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(DonorRadius.control),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: DonorColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
        titleTextStyle: text.titleLarge,
        contentTextStyle: text.bodyMedium?.copyWith(color: DonorColors.muted),
      ),
      datePickerTheme: const DatePickerThemeData(
        backgroundColor: DonorColors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      timePickerTheme: const TimePickerThemeData(
        backgroundColor: DonorColors.surface,
      ),
      checkboxTheme: CheckboxThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5)),
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: DonorColors.primary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(data: data, child: child);
}
