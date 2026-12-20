import 'package:flutter/material.dart';

/// Fixed palette for the ride profile/menu screens (profile, ride history,
/// saved locations, payment methods, about), matching the reference "booking
/// app" look the rider asked to copy exactly. Deliberately NOT wired into
/// the app's shared `AppThemeStyle` system - those 5 styles theme the main
/// map+sheet booking flow, and bolting a second, unrelated accent color onto
/// that shared system would make every other style inconsistent. These
/// screens are their own small, self-contained visual world instead.
abstract final class RideBookingTheme {
  static const background = Color(0xFF121212);
  static const surface = Color(0xFF1C1C1E);
  static const surfaceRaised = Color(0xFF242426);
  static const accent = Color(0xFFD6FF3F);
  static const textPrimary = Colors.white;
  static const textMuted = Color(0xFF9A9A9E);
  static const divider = Color(0xFF2E2E31);
  static const danger = Color(0xFFFF6B6B);

  static const headline = TextStyle(
    color: textPrimary,
    fontWeight: FontWeight.w800,
    fontSize: 20,
    height: 1.2,
  );

  static const body = TextStyle(color: textPrimary, fontSize: 14);
  static const caption = TextStyle(color: textMuted, fontSize: 12);

  static ButtonStyle primaryButton() => FilledButton.styleFrom(
    backgroundColor: accent,
    foregroundColor: Colors.black,
    padding: const EdgeInsets.symmetric(vertical: 17),
    textStyle: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
  );
}
