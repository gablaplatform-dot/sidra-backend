import 'package:flutter/material.dart';

import 'font_group.dart';

const gablaFieldRadius = BorderRadius.all(Radius.circular(12));

/// Keep form controls consistent across app palettes and brightness modes.
InputDecorationThemeData gablaFormInputs(ColorScheme colors, TextTheme text) {
  OutlineInputBorder outline(Color color, [double width = 1]) =>
      OutlineInputBorder(
        borderRadius: gablaFieldRadius,
        borderSide: BorderSide(color: color, width: width),
      );

  final idle = outline(Colors.transparent);
  final label = text.bodyMedium?.copyWith(
    color: colors.onSurfaceVariant,
    fontWeight: FontWeight.w600,
  );
  return InputDecorationThemeData(
    constraints: const BoxConstraints(minHeight: 52),
    isDense: true,
    filled: true,
    fillColor: colors.surfaceContainerHighest,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
    labelStyle: label,
    floatingLabelStyle: label?.copyWith(color: colors.onSurface),
    hintStyle: text.bodyMedium?.copyWith(color: colors.onSurfaceVariant),
    border: idle,
    enabledBorder: idle,
    focusedBorder: outline(colors.onSurfaceVariant, 1.25),
    disabledBorder: idle,
    errorBorder: outline(colors.error),
    focusedErrorBorder: outline(colors.error, 1.5),
    errorMaxLines: 3,
    helperMaxLines: 3,
  );
}

/// Forms use neutral surfaces and inherit the active app accent.
class GablaFormSurface extends StatelessWidget {
  const GablaFormSurface({super.key, required this.child});

  static const canvas = Color(0xFFE4E5E8);
  static const paper = Color(0xFFFCFCFD);
  static const field = Color(0xFFF0EFF3);
  static const ink = Color(0xFF151518);
  static const muted = Color(0xFF5E5E66);
  static const sheetShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
  );

  final Widget child;

  static bool activeIn(ThemeData theme) =>
      theme.extension<_FormSurfaceMarker>() != null;

  @override
  Widget build(BuildContext context) {
    final inherited = Theme.of(context);
    final accent = inherited.colorScheme.primary;
    final onAccent = inherited.colorScheme.onPrimary;
    final base = ThemeData.light(useMaterial3: true);
    final colors = ColorScheme.fromSeed(
      seedColor: accent,
      primary: accent,
      onPrimary: onAccent,
      primaryContainer: accent,
      onPrimaryContainer: onAccent,
      secondaryContainer: accent,
      onSecondaryContainer: onAccent,
      surface: paper,
      onSurface: ink,
      onSurfaceVariant: muted,
      surfaceContainerLow: paper,
      surfaceContainerHigh: field,
      surfaceContainerHighest: field,
      outline: muted,
      outlineVariant: const Color(0xFFD7D6DC),
      surfaceTint: Colors.transparent,
    );
    final text = base.textTheme.apply(fontFamily: 'Inter');
    final headings = text.copyWith(
      headlineMedium: text.headlineMedium?.copyWith(
        fontWeight: FontWeight.w800,
      ),
      headlineSmall: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700),
    );
    const shape = RoundedRectangleBorder(borderRadius: gablaFieldRadius);
    final primary = FilledButton.styleFrom(
      backgroundColor: accent,
      foregroundColor: onAccent,
      minimumSize: const Size(48, 48),
      shape: shape,
      textStyle: text.labelLarge?.copyWith(fontWeight: FontWeight.w700),
    );
    return Theme(
      data: base.copyWith(
        colorScheme: colors,
        textTheme: headings,
        scaffoldBackgroundColor: canvas,
        appBarTheme: const AppBarTheme(
          backgroundColor: canvas,
          foregroundColor: ink,
          surfaceTintColor: Colors.transparent,
        ),
        inputDecorationTheme: gablaFormInputs(colors, headings),
        filledButtonTheme: FilledButtonThemeData(style: primary),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: primary.copyWith(elevation: const WidgetStatePropertyAll(0)),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            backgroundColor: field,
            foregroundColor: ink,
            minimumSize: const Size(48, 48),
            shape: shape,
            side: BorderSide.none,
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(foregroundColor: ink),
        ),
        chipTheme: base.chipTheme.copyWith(
          backgroundColor: field,
          selectedColor: accent,
          secondarySelectedColor: accent,
          side: BorderSide.none,
          checkmarkColor: onAccent,
          labelStyle: text.labelLarge?.copyWith(
            color: WidgetStateColor.resolveWith((states) {
              if (states.contains(WidgetState.disabled)) return muted;
              return states.contains(WidgetState.selected) ? onAccent : ink;
            }),
          ),
          secondaryLabelStyle: text.labelLarge?.copyWith(color: onAccent),
          shape: const StadiumBorder(),
        ),
        progressIndicatorTheme: ProgressIndicatorThemeData(
          color: accent,
          linearTrackColor: field,
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          backgroundColor: paper,
          modalBackgroundColor: paper,
          shape: sheetShape,
        ),
        extensions: [
          ...inherited.extensions.values.where(
            (extension) =>
                extension is! AppTypography && extension is! _FormSurfaceMarker,
          ),
          const AppTypography(heading: 'Inter', body: 'Inter'),
          const _FormSurfaceMarker(),
        ],
        pageTransitionsTheme: inherited.pageTransitionsTheme,
      ),
      child: child,
    );
  }
}

class _FormSurfaceMarker extends ThemeExtension<_FormSurfaceMarker> {
  const _FormSurfaceMarker();

  @override
  _FormSurfaceMarker copyWith() => this;

  @override
  _FormSurfaceMarker lerp(_FormSurfaceMarker? other, double t) => this;
}

/// A visible label above its input, with one accessible label for the pair.
class GablaFormLabel extends StatelessWidget {
  const GablaFormLabel({super.key, required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      label: label,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ExcludeSemantics(
            child: Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 7),
          child,
        ],
      ),
    );
  }
}
