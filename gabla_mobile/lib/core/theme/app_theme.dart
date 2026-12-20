import 'font_group.dart';
import 'form_style.dart';
import 'package:flutter/material.dart';

import 'app_theme_style.dart';
import 'style_tokens.dart';
import '../motion/design_transitions.dart';
import 'styles/cinematic_style.dart';
import 'styles/discover_style.dart';
import 'styles/editorial_style.dart';
import 'styles/gabla_style.dart';

/// Resolves a (style, brightness) pair to the `ThemeData` to render -
/// the single place that knows about all five design styles.
class AppTheme {
  AppTheme._();

  static ThemeData resolve(
    AppThemeStyle style,
    Brightness brightness, [
    List<Color>? palette,
    FontGroup fontGroup = FontGroup.design,
  ]) {
    if (style.isDarkOnly) brightness = Brightness.dark;
    final dark = brightness == Brightness.dark;
    final base = switch (style) {
      AppThemeStyle.gabla => dark ? GablaStyle.dark() : GablaStyle.light(),
      AppThemeStyle.editorial =>
        dark ? EditorialStyle.dark() : EditorialStyle.light(),
      AppThemeStyle.discover =>
        dark ? DiscoverStyle.dark() : DiscoverStyle.light(),
      AppThemeStyle.cinematic => CinematicStyle.dark(),
      AppThemeStyle.orbit =>
        dark ? DiscoverStyle.dark() : DiscoverStyle.light(),
    };
    final colors = palette ?? style.previewSwatches;
    final surface = dark
        ? Color.lerp(colors[2], Colors.black, .88)!
        : colors[2];
    Color ink(Color background) {
      const darkInk = Color(0xFF14191F);
      final luminance = background.computeLuminance();
      if ((luminance + .05) / (darkInk.computeLuminance() + .05) >= 4.5) {
        return darkInk;
      }
      return 1.05 / (luminance + .05) >= 4.5 ? Colors.white : Colors.black;
    }

    final scheme = ColorScheme.fromSeed(
      seedColor: colors[0],
      brightness: ThemeData.estimateBrightnessForColor(surface),
      primary: colors[0],
      onPrimary: ink(colors[0]),
      secondary: colors[1],
      onSecondary: ink(colors[1]),
      surface: surface,
      onSurface: ink(surface),
    );
    // The palette stays intact. Each style puts a different amount of color
    // into its surfaces, from Editorial's paper tones to Orbit's stronger fills.
    final (surfaceTint, tintStrength) = switch (style) {
      AppThemeStyle.gabla => (scheme.primary, .10),
      AppThemeStyle.editorial => (scheme.secondary, .18),
      AppThemeStyle.discover => (scheme.primary, .15),
      AppThemeStyle.cinematic => (scheme.primary, .11),
      AppThemeStyle.orbit => (scheme.secondary, .21),
    };
    final fillBase = dark ? Color.lerp(surface, Colors.white, .07)! : surface;
    Color tone(double strength) =>
        Color.lerp(fillBase, surfaceTint, strength * tintStrength)!;
    final selected = Color.lerp(
      tone(1.2),
      style == AppThemeStyle.editorial ? scheme.secondary : scheme.primary,
      dark ? .26 : .22,
    )!;
    final secondarySurface = Color.lerp(
      surface,
      scheme.secondary,
      dark ? .38 : .32,
    )!;
    final themedScheme = scheme.copyWith(
      surfaceContainerLowest: surface,
      surfaceContainerLow: tone(.62),
      surfaceContainer: tone(1),
      surfaceContainerHigh: tone(1.4),
      surfaceContainerHighest: tone(1.75),
      primaryContainer: selected,
      onPrimaryContainer: ink(selected),
      secondaryContainer: secondarySurface,
      onSecondaryContainer: ink(secondarySurface),
    );
    final tokens = base.extension<StyleTokens>();
    final transitions = DesignTransitions(style);
    final typography = AppTypography(
      heading: fontGroup.heading(style),
      body: fontGroup.body,
    );
    final bodyText = base.textTheme.apply(
      fontFamily: typography.body,
      bodyColor: scheme.onSurface,
      displayColor: scheme.onSurface,
    );
    final text = bodyText.copyWith(
      displayLarge: bodyText.displayLarge?.copyWith(
        fontFamily: typography.heading,
      ),
      displayMedium: bodyText.displayMedium?.copyWith(
        fontFamily: typography.heading,
      ),
      displaySmall: bodyText.displaySmall?.copyWith(
        fontFamily: typography.heading,
      ),
      headlineLarge: bodyText.headlineLarge?.copyWith(
        fontFamily: typography.heading,
      ),
      headlineMedium: bodyText.headlineMedium?.copyWith(
        fontFamily: typography.heading,
      ),
      headlineSmall: bodyText.headlineSmall?.copyWith(
        fontFamily: typography.heading,
      ),
      titleLarge: bodyText.titleLarge?.copyWith(fontFamily: typography.heading),
      titleMedium: bodyText.titleMedium?.copyWith(
        fontFamily: typography.heading,
      ),
    );
    final actionShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(switch (style) {
        AppThemeStyle.editorial => 4,
        AppThemeStyle.gabla => 12,
        AppThemeStyle.discover => 16,
        AppThemeStyle.cinematic => 10,
        AppThemeStyle.orbit => 22,
      }),
    );
    final chipShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(
        style == AppThemeStyle.editorial ? 4 : 999,
      ),
    );
    final chipLabel = text.labelLarge?.copyWith(
      color: WidgetStateColor.resolveWith((states) {
        if (states.contains(WidgetState.disabled))
          return scheme.onSurfaceVariant;
        return states.contains(WidgetState.selected)
            ? themedScheme.onPrimaryContainer
            : scheme.onSurface;
      }),
    );
    final buttonLabel = text.labelLarge?.copyWith(fontWeight: FontWeight.w700);
    return base.copyWith(
      colorScheme: themedScheme,
      extensions: [
        typography,
        if (tokens != null)
          tokens.copyWith(
            heroGradient: [colors[0], colors[1]],
            eyebrowStyle: tokens.eyebrowStyle.copyWith(color: scheme.primary),
            sectionTitleStyle: tokens.sectionTitleStyle.copyWith(
              color: scheme.onSurface,
              fontFamily: typography.heading,
            ),
          ),
      ],
      scaffoldBackgroundColor: surface,
      textTheme: text,
      appBarTheme: base.appBarTheme.copyWith(
        backgroundColor: surface,
        foregroundColor: scheme.onSurface,
        titleTextStyle: text.titleLarge,
      ),
      cardTheme: base.cardTheme.copyWith(
        color: themedScheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
      ),
      inputDecorationTheme: gablaFormInputs(themedScheme, text),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          shape: actionShape,
          textStyle: buttonLabel,
          elevation: 0,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          shape: actionShape,
          textStyle: buttonLabel,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          backgroundColor: themedScheme.surfaceContainerHigh,
          foregroundColor: scheme.onSurface,
          shape: actionShape,
          side: BorderSide.none,
          textStyle: buttonLabel,
        ),
      ),
      chipTheme: base.chipTheme.copyWith(
        backgroundColor: themedScheme.surfaceContainer,
        selectedColor: selected,
        secondarySelectedColor: selected,
        labelStyle: chipLabel,
        secondaryLabelStyle: text.labelLarge?.copyWith(
          color: themedScheme.onPrimaryContainer,
        ),
        checkmarkColor: themedScheme.onPrimaryContainer,
        side: BorderSide.none,
        shape: chipShape,
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          shape: WidgetStatePropertyAll(actionShape),
          side: const WidgetStatePropertyAll(BorderSide.none),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled))
              return themedScheme.surfaceContainerLow;
            return states.contains(WidgetState.selected)
                ? selected
                : themedScheme.surfaceContainer;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled))
              return scheme.onSurface.withValues(alpha: .38);
            return states.contains(WidgetState.selected)
                ? themedScheme.onPrimaryContainer
                : scheme.onSurface;
          }),
        ),
      ),
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          for (final platform in TargetPlatform.values) platform: transitions,
        },
      ),
    );
  }
}
