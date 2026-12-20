import '../../../core/network/api_client.dart';
import '../domain/nearby_driver.dart';
import '../domain/ride_estimate.dart';
import '../domain/ride_location.dart';
import '../domain/ride_trip.dart';

/// `/rides/*` - mirrors `public_app/src/pages/Ride.jsx`.
class RideRepository {
  RideRepository(this._client);

  final ApiClient _client;

  Future<RideEstimate> estimate({
    required String vehicleType,
    required RideLocation pickup,
    required RideLocation dropoff,
  }) async {
    final data = await _client.post<Map<String, dynamic>>('/rides/estimate', body: {
      'vehicleType': vehicleType,
      'pickup': pickup.toJson(),
      'dropoff': dropoff.toJson(),
    });
    return RideEstimate.fromJson(data);
  }

  Future<RideTrip> createTrip({
    required String vehicleType,
    required RideLocation pickup,
    required RideLocation dropoff,
    required String paymentMethod,
    String? phone,
    String? preferredDriverId,
  }) async {
    final data = await _client.post<Map<String, dynamic>>('/rides/trips', body: {
      'vehicleType': vehicleType,
      'pickup': pickup.toJson(),
      'dropoff': dropoff.toJson(),
      'paymentMethod': paymentMethod,
      if (paymentMethod == 'mobile_money' && phone != null) 'phone': phone,
      'preferredDriverId': ?preferredDriverId,
    });
    return RideTrip.fromJson(data);
  }

  Future<List<NearbyDriver>> nearbyDrivers({
    required String vehicleType,
    required RideLocation pickup,
  }) async {
    final data = await _client.get<Map<String, dynamic>>(
      '/rides/nearby-drivers',
      query: {'vehicleType': vehicleType, 'lat': pickup.lat, 'lng': pickup.lng},
    );
    final items = (data['items'] as List?) ?? const [];
    return items
        .map((item) => NearbyDriver.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
  }

  Future<RideTrip> fetchTrip(String tripId) async {
    final data = await _client.get<Map<String, dynamic>>('/rides/trips/$tripId');
    return RideTrip.fromJson(data);
  }

  Future<RideTrip> confirmTrip(String tripId) async {
    final data = await _client.post<Map<String, dynamic>>('/rides/trips/$tripId/confirm');
    return RideTrip.fromJson(data);
  }

  Future<void> cancelTrip(String tripId) async {
    await _client.post<dynamic>('/rides/trips/$tripId/cancel', body: const {});
  }

  Future<List<RideTrip>> listMyTrips({int limit = 20}) async {
    final data = await _client.get<Map<String, dynamic>>('/rides/trips/mine?limit=$limit');
    final items = (data['items'] as List?) ?? const [];
    return items
        .map((item) => RideTrip.fromJson(Map<String, dynamic>.from(item as Map)))
        .toList();
  }
}
