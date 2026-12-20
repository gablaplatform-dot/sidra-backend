import 'package:intl/intl.dart';

const stayRoot = '/services/guest-houses';
const stayHostRoot = '/profile/services/guest-houses';
const stayRoomTypes = [
  'Single',
  'Double',
  'Twin',
  'Family',
  'Suite',
  'Dormitory',
];
const stayAmenities = [
  'Wi-Fi',
  'Private bathroom',
  'Hot water',
  'Parking',
  'Air conditioning',
  'Breakfast',
  'Kitchen',
  'TV',
  'Pool',
  'Accessible entrance',
];

DateTime kampalaClock(DateTime time) =>
    time.toUtc().add(const Duration(hours: 3));
String stayTime(DateTime time) =>
    DateFormat('EEE, d MMM yyyy · h:mm a').format(kampalaClock(time));
DateTime? _date(Object? value) =>
    value is String ? DateTime.tryParse(value) : null;
List<String> _strings(Object? value) =>
    (value as List? ?? []).whereType<String>().toList();
Iterable<Map<String, dynamic>> stayMaps(Object? value) =>
    (value as List? ?? []).whereType<Map<String, dynamic>>();

enum StayUnit {
  hour('Hourly'),
  day('Daily');

  const StayUnit(this.label);
  final String label;
}

class StayRange {
  const StayRange(this.start, this.end);
  final DateTime start, end;

  factory StayRange.fromJson(Map<String, dynamic> json) =>
      StayRange(_date(json['startsAt'])!, _date(json['endsAt'])!);

  int units(StayUnit unit) =>
      (end.difference(start).inMilliseconds /
              Duration(hours: unit == StayUnit.hour ? 1 : 24).inMilliseconds)
          .ceil();

  bool overlaps(StayRange other) =>
      start.isBefore(other.end) && end.isAfter(other.start);
  bool get canRequest =>
      start.isAfter(DateTime.now()) &&
      end.difference(start) >= const Duration(hours: 1) &&
      end.difference(start) <= const Duration(days: 90);
}

class StayRoom {
  StayRoom.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      roomType = json['roomType'] as String,
      capacity = json['capacity'] as int,
      description = json['description'] as String? ?? '',
      amenities = _strings(json['amenities']),
      photos = _strings(json['photos']),
      hourlyRate = json['hourlyRate'] as int?,
      dailyRate = json['dailyRate'] as int?,
      availableFrom = _date(json['availableFrom']),
      availableUntil = _date(json['availableUntil']),
      active = json['active'] != false,
      booked = stayMaps(json['booked']).map(StayRange.fromJson).toList();

  final String id, name, roomType, description;
  final int capacity;
  final List<String> amenities, photos;
  final int? hourlyRate, dailyRate;
  final DateTime? availableFrom, availableUntil;
  final bool active;
  final List<StayRange> booked;

  int? rate(StayUnit unit) => unit == StayUnit.hour ? hourlyRate : dailyRate;

  bool canBook(StayRange range, StayUnit unit) =>
      active &&
      rate(unit) != null &&
      (availableFrom == null || !range.start.isBefore(availableFrom!)) &&
      (availableUntil == null || !range.end.isAfter(availableUntil!)) &&
      !booked.any(range.overlaps);
}

class StaySite {
  StaySite.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      name = json['name'] as String,
      address = json['address'] as String,
      description = json['description'] as String? ?? '',
      rules = json['rules'] as String? ?? '',
      host = json['host'] as String?,
      lat = (json['lat'] as num).toDouble(),
      lng = (json['lng'] as num).toDouble(),
      distance = (json['distanceKm'] as num?)?.toDouble(),
      photo = json['photo'] as String?,
      hourlyFrom = json['hourlyFrom'] as int?,
      dailyFrom = json['dailyFrom'] as int?,
      roomCount = json['roomCount'] as int?,
      rooms = stayMaps(json['rooms']).map(StayRoom.fromJson).toList();

  final String id, name, address, description, rules;
  final String? photo, host;
  final double lat, lng;
  final double? distance;
  final int? hourlyFrom, dailyFrom, roomCount;
  final List<StayRoom> rooms;
}

class StayDetails {
  StayDetails.fromJson(Map<String, dynamic> json)
    : site = StaySite.fromJson(json['site'] as Map<String, dynamic>),
      cost = json['cost'] as int,
      balance = json['balance'] as int?,
      unlocked = json['unlocked'] == true,
      owned = json['owned'] == true;

  final StaySite site;
  final int cost;
  final int? balance;
  final bool unlocked, owned;
}

class StayBooking {
  StayBooking.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      siteName = (json['site'] as Map)['name'] as String,
      hostId = (json['site'] as Map)['providerId'] as String?,
      guestName = json['guestName'] as String?,
      status = json['status'] as String,
      guests = json['guests'] as int,
      total = json['totalUgx'] as int,
      range = StayRange.fromJson(json),
      rooms = stayMaps(
        json['rooms'],
      ).map((room) => room['name'] as String).toList(),
      note = json['note'] as String? ?? '',
      rules = json['rules'] as String? ?? '';

  final String id, siteName, status, note, rules;
  final String? guestName, hostId;
  final List<String> rooms;
  final int guests, total;
  final StayRange range;

  String get statusLabel => switch (status) {
    'pending' =>
      range.start.isBefore(DateTime.now())
          ? 'Request expired'
          : 'Awaiting host',
    'confirmed' => 'Confirmed',
    'declined' => 'Declined',
    'cancelled' => 'Cancelled',
    _ => status,
  };
}
