import 'package:flutter/material.dart';

/// The app's visual system: a graphite, tool-like palette in the spirit of a
/// code editor. Surfaces are told apart by hairline borders rather than by
/// tinted fills, corners are tight, and the "act here" color is plain
/// high-contrast ink (white on dark, near-black on light) instead of a
/// saturated brand hue.
///
/// Every screen styles itself through the [ThemeData] built here; widgets
/// should read [ColorScheme] roles and [AppSpacing]/[AppRadius] tokens
/// instead of hard-coding colors, paddings or corner radii.
abstract final class AppTheme {
  /// Launcher icon color. Used for the notification accent only; the UI
  /// itself stays neutral so the icon is the one splash of color.
  static const brand = Color(0xFFD97757);

  /// "Connected / running" status color, the only hue the UI uses besides
  /// errors.
  static const live = Color(0xFF3FB27F);

  static ThemeData light() => _build(_lightScheme);

  static ThemeData dark() => _build(_darkScheme);

  static const _darkScheme = ColorScheme(
    brightness: Brightness.dark,
    primary: Color(0xFFEDEFF2),
    onPrimary: Color(0xFF0E1012),
    primaryContainer: Color(0xFF262A2F),
    onPrimaryContainer: Color(0xFFEDEFF2),
    secondary: Color(0xFFB4BBC3),
    onSecondary: Color(0xFF0E1012),
    secondaryContainer: Color(0xFF22262A),
    onSecondaryContainer: Color(0xFFDDE1E5),
    tertiary: Color(0xFF8FB8FF),
    onTertiary: Color(0xFF0E1012),
    error: Color(0xFFFF7A6E),
    onError: Color(0xFF1A0503),
    errorContainer: Color(0xFF3A1714),
    onErrorContainer: Color(0xFFFFD9D4),
    surface: Color(0xFF0E1012),
    onSurface: Color(0xFFE6E8EB),
    onSurfaceVariant: Color(0xFF969DA6),
    surfaceContainerLowest: Color(0xFF0A0B0D),
    surfaceContainerLow: Color(0xFF14171A),
    surfaceContainer: Color(0xFF181B1F),
    surfaceContainerHigh: Color(0xFF1E2226),
    surfaceContainerHighest: Color(0xFF272B30),
    outline: Color(0xFF3A3F46),
    outlineVariant: Color(0xFF24282D),
    inverseSurface: Color(0xFFE6E8EB),
    onInverseSurface: Color(0xFF15181B),
    inversePrimary: Color(0xFF15181B),
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: Colors.transparent,
  );

  static const _lightScheme = ColorScheme(
    brightness: Brightness.light,
    primary: Color(0xFF16191D),
    onPrimary: Color(0xFFFFFFFF),
    primaryContainer: Color(0xFFE9ECEF),
    onPrimaryContainer: Color(0xFF16191D),
    secondary: Color(0xFF4F5761),
    onSecondary: Color(0xFFFFFFFF),
    secondaryContainer: Color(0xFFEDEFF2),
    onSecondaryContainer: Color(0xFF1F2328),
    tertiary: Color(0xFF2F62D6),
    onTertiary: Color(0xFFFFFFFF),
    error: Color(0xFFC8372D),
    onError: Color(0xFFFFFFFF),
    errorContainer: Color(0xFFFCE4E1),
    onErrorContainer: Color(0xFF5C120C),
    surface: Color(0xFFF6F7F9),
    onSurface: Color(0xFF16191D),
    onSurfaceVariant: Color(0xFF5E6670),
    surfaceContainerLowest: Color(0xFFFFFFFF),
    surfaceContainerLow: Color(0xFFFFFFFF),
    surfaceContainer: Color(0xFFF1F3F5),
    surfaceContainerHigh: Color(0xFFECEEF1),
    surfaceContainerHighest: Color(0xFFE3E6EA),
    outline: Color(0xFFC6CBD2),
    outlineVariant: Color(0xFFE2E5E9),
    inverseSurface: Color(0xFF1C1F23),
    onInverseSurface: Color(0xFFEDEFF2),
    inversePrimary: Color(0xFFEDEFF2),
    shadow: Colors.black,
    scrim: Colors.black,
    surfaceTint: Colors.transparent,
  );

  static ThemeData _build(ColorScheme scheme) {
    final base = ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      brightness: scheme.brightness,
      visualDensity: VisualDensity.standard,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      splashFactory: InkSparkle.splashFactory,
    );
    final text = base.textTheme.apply(
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final hairline = BorderSide(color: scheme.outlineVariant);

    return base.copyWith(
      scaffoldBackgroundColor: scheme.surface,
      textTheme: text.copyWith(
        headlineMedium: text.headlineMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.6,
        ),
        headlineSmall: text.headlineSmall?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.4,
        ),
        titleLarge: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
        titleMedium: text.titleMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
        titleSmall: text.titleSmall?.copyWith(fontWeight: FontWeight.w600),
        labelLarge: text.labelLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.1,
        ),
        labelMedium: text.labelMedium?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
        ),
      ),
      iconTheme: IconThemeData(color: scheme.onSurfaceVariant, size: 22),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleSpacing: AppSpacing.lg,
        titleTextStyle: text.titleLarge?.copyWith(
          fontWeight: FontWeight.w600,
          letterSpacing: -0.3,
        ),
        iconTheme: IconThemeData(color: scheme.onSurface),
        actionsIconTheme: IconThemeData(color: scheme.onSurfaceVariant),
        shape: Border(bottom: hairline),
      ),
      cardTheme: CardThemeData(
        elevation: 0,
        margin: EdgeInsets.zero,
        color: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(AppRadius.lg),
          side: hairline,
        ),
      ),
      listTileTheme: ListTileThemeData(
        contentPadding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg),
        minVerticalPadding: AppSpacing.md,
        iconColor: scheme.onSurfaceVariant,
        titleTextStyle: text.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
        subtitleTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(AppRadius.md),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        hintStyle: text.bodyLarge?.copyWith(color: scheme.onSurfaceVariant),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.lg,
          vertical: AppSpacing.md + 2,
        ),
        border: OutlineInputBorder(
          borderRadius: const BorderRadius.all(AppRadius.md),
          borderSide: BorderSide(color: scheme.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(AppRadius.md),
          borderSide: BorderSide(color: scheme.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(AppRadius.md),
          borderSide: BorderSide(color: scheme.onSurface, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(AppRadius.md),
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: const BorderRadius.all(AppRadius.md),
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        selectedColor: scheme.primaryContainer,
        side: BorderSide(color: scheme.outline),
        labelStyle: text.labelLarge?.copyWith(color: scheme.onSurface),
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.sm),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(AppRadius.sm),
        ),
        showCheckmark: false,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xl),
          textStyle: text.labelLarge,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(AppRadius.md),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 48),
          foregroundColor: scheme.onSurface,
          textStyle: text.labelLarge,
          side: BorderSide(color: scheme.outline),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(AppRadius.md),
          ),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          foregroundColor: scheme.onSurface,
          textStyle: text.labelLarge,
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(AppRadius.md),
          ),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(48, 48),
          shape: const RoundedRectangleBorder(
            borderRadius: BorderRadius.all(AppRadius.md),
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        extendedTextStyle: text.labelLarge?.copyWith(fontSize: 15),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(AppRadius.md),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        dragHandleSize: const Size(36, 4),
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.vertical(top: AppRadius.xl),
          side: hairline,
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(AppRadius.md),
          side: hairline,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: const BorderRadius.all(AppRadius.xl),
          side: hairline,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: text.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.all(AppRadius.md),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        space: 1,
        thickness: 1,
      ),
      switchTheme: SwitchThemeData(
        trackOutlineColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? Colors.transparent
              : scheme.outline,
        ),
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.outline,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.surfaceContainerHigh,
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.onSurface,
        linearTrackColor: scheme.surfaceContainerHigh,
      ),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: const BorderRadius.all(AppRadius.sm),
        ),
        textStyle: text.bodySmall?.copyWith(color: scheme.onInverseSurface),
      ),
    );
  }
}

/// Monospace text for hosts, paths, versions and commit hashes: anything
/// the user would otherwise read in a terminal.
abstract final class AppTypography {
  static const monoFamily = 'monospace';
  static const monoFallback = ['RobotoMono', 'Menlo', 'Courier New'];

  static TextStyle? mono(TextStyle? base) => base?.copyWith(
    fontFamily: monoFamily,
    fontFamilyFallback: monoFallback,
    letterSpacing: 0,
  );
}

/// Spacing scale (4-pt grid).
abstract final class AppSpacing {
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Corner radii, from small controls (keys, chips) up to sheets. Kept tight
/// on purpose: large, pill-like corners read as a template.
abstract final class AppRadius {
  static const sm = Radius.circular(6);
  static const md = Radius.circular(8);
  static const lg = Radius.circular(12);
  static const xl = Radius.circular(16);
}
