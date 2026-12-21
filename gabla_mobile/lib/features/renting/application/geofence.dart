import '../../../core/network/api_exception.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

/// How far (in meters) a provider may be from the confirmed property location
/// while still taking photos or submitting a Renting listing - generous
/// enough for ordinary GPS drift (worse indoors or in a built-up area),
/// tight enough that they have to actually be there. This is the one place
/// to retune it if real-world reports call for a wider or narrower margin.
const rentingGeofenceRadiusMeters = 150.0;

class GeofenceResult {
  const GeofenceResult({required this.withinRange, required this.distanceMeters});
  final bool withinRange;
  final double distanceMeters;
}

/// A fresh device GPS fix, requesting permission and prompting to enable
/// location services as needed. Throws a descriptive [StateError] rather
/// than a raw platform exception when it can't get one.
Future<Position> currentDevicePosition() async {
  var permission = await Geolocator.checkPermission();
  if (permission == LocationPermission.denied) {
    permission = await Geolocator.requestPermission();
  }
  if (permission == LocationPermission.denied ||
      permission == LocationPermission.deniedForever) {
    throw UserFacingException('Location permission was denied.');
  }
  if (!await Geolocator.isLocationServiceEnabled()) {
    throw UserFacingException('Turn on location services to continue.');
  }
  return Geolocator.getCurrentPosition(
    locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
  );
}

/// Takes a fresh GPS fix and checks it against the confirmed property
/// location - the anti-fraud check behind Renting's "you must be at the
/// property to add photos or submit" rule.
Future<GeofenceResult> checkRentingGeofence(double anchorLat, double anchorLng) async {
  final position = await currentDevicePosition();
  final distance = const Distance().as(
    LengthUnit.Meter,
    LatLng(anchorLat, anchorLng),
    LatLng(position.latitude, position.longitude),
  );
  return GeofenceResult(
    withinRange: distance <= rentingGeofenceRadiusMeters,
    distanceMeters: distance,
  );
}
