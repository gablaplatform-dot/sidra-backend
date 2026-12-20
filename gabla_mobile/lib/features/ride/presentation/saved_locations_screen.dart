import '../../../core/widgets/async_value_view.dart';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/location/google_place_picker.dart';
import '../application/ride_providers.dart';
import '../domain/saved_place.dart';
import 'ride_booking_theme.dart';

class SavedLocationsScreen extends ConsumerStatefulWidget {
  const SavedLocationsScreen({super.key});

  @override
  ConsumerState<SavedLocationsScreen> createState() => _SavedLocationsScreenState();
}

class _SavedLocationsScreenState extends ConsumerState<SavedLocationsScreen> {
  List<SavedPlace> _places = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final places = await ref.read(savedPlacesStoreProvider).list();
    if (mounted) setState(() {
      _places = places;
      _loading = false;
    });
  }

  Future<void> _addPlace() async {
    final labelController = TextEditingController();
    final label = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: RideBookingTheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.viewInsetsOf(ctx).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Name this place', style: RideBookingTheme.headline),
            const SizedBox(height: 14),
            TextField(
              controller: labelController,
              autofocus: true,
              style: const TextStyle(color: Colors.white),
              decoration: const InputDecoration(
                labelText: 'Place name',
                labelStyle: TextStyle(color: RideBookingTheme.textMuted),
                floatingLabelStyle: TextStyle(color: Colors.white),
                hintText: 'e.g. Home, Work',
                hintStyle: TextStyle(color: RideBookingTheme.textMuted),
                filled: true,
                fillColor: RideBookingTheme.surfaceRaised,
              ),
            ),
            const SizedBox(height: 16),
            FilledButton(
              style: RideBookingTheme.primaryButton(),
              onPressed: () => Navigator.pop(ctx, labelController.text.trim()),
              child: const Text('Next'),
            ),
          ],
        ),
      ),
    );
    if (label == null || label.isEmpty || !mounted) return;

    final location = await pickGoogleLocation(context, title: 'Set location for "$label"');
    if (location == null || !mounted) return;

    await ref.read(savedPlacesStoreProvider).add(
      SavedPlace(id: _generateId(), label: label, location: location),
    );
    await _load();
  }

  Future<void> _removePlace(String id) async {
    await ref.read(savedPlacesStoreProvider).remove(id);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RideBookingTheme.background,
      appBar: AppBar(
        backgroundColor: RideBookingTheme.background,
        foregroundColor: RideBookingTheme.textPrimary,
        elevation: 0,
        title: const Text('Saved Locations', style: RideBookingTheme.headline),
      ),
      floatingActionButton: FloatingActionButton(
        backgroundColor: RideBookingTheme.accent,
        foregroundColor: Colors.black,
        onPressed: _addPlace,
        child: const Icon(Icons.add_rounded),
      ),
      body: _loading
          ? const PageLoadingPlaceholder(color: RideBookingTheme.surfaceRaised)
          : _places.isEmpty
          ? const Center(
              child: Text(
                'Save a place like Home or Work\nto find it faster next time.',
                textAlign: TextAlign.center,
                style: RideBookingTheme.caption,
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: _places.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final place = _places[index];
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: RideBookingTheme.surface,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        decoration: const BoxDecoration(
                          color: RideBookingTheme.surfaceRaised,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          place.label.toLowerCase() == 'home'
                              ? Icons.home_rounded
                              : place.label.toLowerCase() == 'work'
                              ? Icons.work_outline_rounded
                              : Icons.location_on_outlined,
                          color: RideBookingTheme.accent,
                          size: 18,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              place.label,
                              style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 14,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              place.location.address,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: RideBookingTheme.caption,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: () => _removePlace(place.id),
                        icon: const Icon(
                          Icons.delete_outline_rounded,
                          color: RideBookingTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}

String _generateId() =>
    '${DateTime.now().microsecondsSinceEpoch}-${Random().nextInt(1 << 32)}';
