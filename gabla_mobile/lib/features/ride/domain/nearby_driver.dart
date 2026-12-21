import '../../../core/utils/display_labels.dart';
import '../../../core/utils/parsing.dart';

/// One entry in the "choose your driver" list/map - an available driver near
/// the rider's pickup point, returned by `GET /rides/nearby-drivers`.
class NearbyDriver {
  const NearbyDriver({
    required this.id,
    required this.lat,
    required this.lng,
    this.name,
    this.avatarUrl,
    this.vehicleModel,
    this.licensePlate,
    this.ratingAvg,
    this.distanceKm,
  });

  factory NearbyDriver.fromJson(Map<String, dynamic> json) => NearbyDriver(
    id: json['id'] as String,
    lat: asNum(json['lat'])!.toDouble(),
    lng: asNum(json['lng'])!.toDouble(),
    name: entityDisplayName(json['name'], ids: [json['id']]),
    avatarUrl: json['avatarUrl'] as String?,
    vehicleModel: json['vehicleModel'] as String?,
    licensePlate: json['licensePlate'] as String?,
    ratingAvg: asNum(json['ratingAvg'])?.toDouble(),
    distanceKm: asNum(json['distanceKm'])?.toDouble(),
  );

  final String id;
  final double lat;
  final double lng;
  final String? name;
  final String? avatarUrl;
  final String? vehicleModel;
  final String? licensePlate;
  final double? ratingAvg;
  final double? distanceKm;
}

