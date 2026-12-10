import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/saved_place.dart';

/// Persists the rider's named place shortcuts (Home, Work, ...) on-device.
/// There's no backend endpoint for this yet - mirrors `ActiveRideStore`'s
/// approach of keeping purely local, per-device state in SharedPreferences.
class SavedPlacesStore {
  static const _key = 'gabla_saved_places';

  Future<List<SavedPlace>> list() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List;
      return decoded
          .map((e) => SavedPlace.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> add(SavedPlace place) async {
    final places = await list();
    places.add(place);
    await _save(places);
  }

  Future<void> remove(String id) async {
    final places = await list();
    places.removeWhere((p) => p.id == id);
    await _save(places);
  }

  Future<void> _save(List<SavedPlace> places) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(places.map((p) => p.toJson()).toList()));
  }
}
