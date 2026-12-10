import 'ride_location.dart';

/// A rider-named shortcut (Home, Work, ...) saved from the device, not the
/// backend - there's no saved-places API yet, so this is purely local state
/// kept with [SavedPlacesStore].
class SavedPlace {
  const SavedPlace({required this.id, required this.label, required this.location});

  factory SavedPlace.fromJson(Map<String, dynamic> json) => SavedPlace(
    id: json['id'] as String,
    label: json['label'] as String,
    location: RideLocation.fromJson(Map<String, dynamic>.from(json['location'] as Map)),
  );

  final String id;
  final String label;
  final RideLocation location;

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'location': location.toJson(),
  };
}
