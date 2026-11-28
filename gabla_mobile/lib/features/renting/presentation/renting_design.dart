import 'package:flutter/material.dart';

/// Renting's own visual signature within Gabla: a warm coral against the
/// app's cooler blue brand, carried by price badges, selected chips and map
/// markers - the one accent this module is remembered by, kept out of
/// anything shared with the rest of the app.
class RentingColors {
  RentingColors._();
  static const accent = Color(0xFFFF6A4D);
  static const accentDark = Color(0xFFE2502F);
  static const cream = Color(0xFFFBF7F2);
  static const ink = Color(0xFF1A1A2E);
}

/// Short price text for tight spaces (map pins): "UGX 800K", "UGX 1.2M".
String shortUgx(num value) {
  if (value >= 1000000) {
    final m = value / 1000000;
    return 'UGX ${m == m.roundToDouble() ? m.toStringAsFixed(0) : m.toStringAsFixed(1)}M';
  }
  if (value >= 1000) return 'UGX ${(value / 1000).round()}K';
  return 'UGX ${value.round()}';
}
