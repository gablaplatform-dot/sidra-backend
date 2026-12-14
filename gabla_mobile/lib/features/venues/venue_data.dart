import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/network_providers.dart';
import '../auth/application/session_controller.dart';
import '../coins/contact_quote.dart';

const venueRoot = '/services/venues';
const venueHostRoot = '/profile/services/venues';
typedef VenueJson = Map<String, dynamic>;

List<VenueJson> _rows(Object? value) =>
    (value as List? ?? const []).cast<VenueJson>();
List<String> _strings(Object? value) =>
    (value as List? ?? const []).cast<String>();

typedef VenueWindow = ({DateTime startsAt, DateTime endsAt});

Map<String, String> venueWindowQuery(VenueWindow? window) => {
  if (window != null) ...{
    'startsAt': window.startsAt.toUtc().toIso8601String(),
    'endsAt': window.endsAt.toUtc().toIso8601String(),
  },
};

VenueWindow? readVenueWindow(Map<String, String> query) {
  final start = DateTime.tryParse(query['startsAt'] ?? '');
  final end = DateTime.tryParse(query['endsAt'] ?? '');
  if (start == null || end == null) return null;
  final length = end.difference(start);
  return start.isAfter(DateTime.now()) &&
          length >= const Duration(minutes: 30) &&
          length <= const Duration(hours: 24)
      ? (startsAt: start, endsAt: end)
      : null;
}

typedef VenueSearch = ({
  String text,
  int page,
  double? lat,
  double? lng,
  double radius,
  int? guests,
  int? minPrice,
  int? maxPrice,
  VenueWindow? window,
});
typedef VenueDetailQuery = ({String id, VenueWindow? window});
typedef VenueBookingQuery = ({bool host, int page, String? status});

class VenueResult {
  VenueResult.fromJson(VenueJson json)
    : id = json['id'] as String,
      name = json['name'] as String,
      address = json['address'] as String,
      photo = json['photo'] as String?,
      distanceKm = (json['distanceKm'] as num?)?.toDouble(),
      fromUgx = json['fromUgx'] as int,
      capacity = json['capacity'] as int,
      spaceCount = json['spaceCount'] as int;

  final String id, name, address;
  final String? photo;
  final double? distanceKm;
  final int fromUgx, capacity, spaceCount;
}

class Venue {
  Venue.fromJson(VenueJson json)
    : id = json['id'] as String,
      name = json['name'] as String,
      address = json['address'] as String,
      info = json['info'] as String,
      lat = (json['lat'] as num).toDouble(),
      lng = (json['lng'] as num).toDouble(),
      hasContact = json['hasContact'] as bool? ?? false,
      contactPhone = json['contactPhone'] as String?,
      host = (json['provider'] as Map?)?['businessName'] as String?,
      photos = _strings(json['photos']),
      active = json['active'] as bool? ?? true,
      spaces = _rows(json['spaces']).map(VenueSpace.fromJson).toList();

  final String id, name, address, info;
  final String? host, contactPhone;
  final bool hasContact;
  final double lat, lng;
  final List<String> photos;
  final List<VenueSpace> spaces;
  final bool active;
}

class VenueSpace {
  VenueSpace.fromJson(VenueJson json)
    : id = json['id'] as String,
      name = json['name'] as String,
      info = json['info'] as String,
      capacity = json['capacity'] as int,
      amenities = _strings(json['amenities']),
      photos = _strings(json['photos']),
      weekdays = (json['weekdays'] as List).cast<int>(),
      opensMinute = json['opensMinute'] as int,
      closesMinute = json['closesMinute'] as int,
      active = json['active'] as bool? ?? true,
      available = json['available'] as bool?,
      packages = _rows(json['packages']).map(VenuePackage.fromJson).toList();

  final String id, name, info;
  final int capacity, opensMinute, closesMinute;
  final List<String> amenities, photos;
  final List<int> weekdays;
  final bool active;
  final bool? available;
  final List<VenuePackage> packages;
}

class VenuePackage {
  VenuePackage.fromJson(VenueJson json)
    : id = json['id'] as String,
      name = json['name'] as String,
      info = json['info'] as String,
      baseUgx = json['baseUgx'] as int,
      version = json['updatedAt'] as String,
      active = json['active'] as bool? ?? true,
      extras = _rows(json['extras']).map(VenueExtra.fromJson).toList();

  final String id, name, info, version;
  final int baseUgx;
  final bool active;
  final List<VenueExtra> extras;
}

class VenueExtra {
  const VenueExtra({
    required this.id,
    required this.label,
    required this.price,
    required this.perGuest,
  });

  VenueExtra.fromJson(VenueJson json)
    : id = json['id'] as String,
      label = json['label'] as String,
      price = json['priceUgx'] as int,
      perGuest = json['perGuest'] as bool;

  final String id, label;
  final int price;
  final bool perGuest;

  int cost(int guests) => perGuest ? price * guests : price;
  VenueJson toJson() => {
    'id': id,
    'label': label,
    'priceUgx': price,
    'perGuest': perGuest,
  };
}

class VenueBooking {
  VenueBooking.fromJson(VenueJson json)
    : id = json['id'] as String,
      venueId = json['venueId'] as String,
      status = json['status'] as String,
      note = json['note'] as String,
      guestName = json['guestName'] as String?,
      external = json['source'] == 'external',
      guests = json['guests'] as int?,
      total = json['totalUgx'] as int?,
      window = (
        startsAt: DateTime.parse(json['startsAt'] as String),
        endsAt: DateTime.parse(json['endsAt'] as String),
      ),
      details = json['details'] as VenueJson;

  final String id, venueId, status, note;
  final String? guestName;
  final bool external;
  final int? guests, total;
  final VenueWindow window;
  final VenueJson details;

  String get venue => details['venueName'] as String;
  String get space => details['spaceName'] as String;
  String? get package => details['packageName'] as String?;
  List<VenueExtra> get extras =>
      _rows(details['extras']).map(VenueExtra.fromJson).toList();
}

final venueRepositoryProvider = Provider(
  (ref) => VenueRepository(ref.watch(apiClientProvider)),
);

final venueSearchProvider = FutureProvider.autoDispose
    .family<({List<VenueResult> items, int total}), VenueSearch>(
      (ref, query) => ref.watch(venueRepositoryProvider).search(query),
    );

final venueDetailProvider = FutureProvider.autoDispose
    .family<Venue, VenueDetailQuery>(
      (ref, query) => ref.watch(venueRepositoryProvider).detail(query),
    );

final hostVenuesProvider = FutureProvider.autoDispose<List<Venue>>((ref) {
  ref.watch(
    sessionControllerProvider.select((state) => state.valueOrNull?.user.id),
  );
  return ref.watch(venueRepositoryProvider).hostSites();
});

final venueBookingsProvider = FutureProvider.autoDispose
    .family<({List<VenueBooking> items, bool more}), VenueBookingQuery>((
      ref,
      query,
    ) {
      ref.watch(
        sessionControllerProvider.select((state) => state.valueOrNull?.user.id),
      );
      return ref.watch(venueRepositoryProvider).bookings(query);
    });

final venueContactProvider = FutureProvider.autoDispose
    .family<ContactQuote, String>((ref, id) {
      ref.watch(
        sessionControllerProvider.select((state) => state.valueOrNull?.user.id),
      );
      return ref.watch(venueRepositoryProvider).quoteContact(id);
    });

class VenueRepository {
  VenueRepository(this._api);
  final ApiClient _api;
  static const _path = '/venues';

  Future<({List<VenueResult> items, int total})> search(
    VenueSearch query,
  ) async {
    final data = await _api.get<VenueJson>(
      '$_path/sites',
      query: {
        if (query.text.isNotEmpty) 'q': query.text,
        'page': query.page,
        if (query.lat != null) ...{
          'lat': query.lat,
          'lng': query.lng,
          'radiusKm': query.radius,
        },
        if (query.guests != null) 'guests': query.guests,
        if (query.minPrice != null) 'minPrice': query.minPrice,
        if (query.maxPrice != null) 'maxPrice': query.maxPrice,
        ...venueWindowQuery(query.window),
      },
    );
    return (
      items: _rows(data['items']).map(VenueResult.fromJson).toList(),
      total: data['total'] as int,
    );
  }

  Future<Venue> detail(VenueDetailQuery query) async => Venue.fromJson(
    await _api.get<VenueJson>(
      '$_path/sites/${query.id}',
      query: venueWindowQuery(query.window),
    ),
  );

  Future<ContactQuote> quoteContact(String id) async {
    final data = await _api.get<VenueJson>('$_path/sites/$id/contact');
    return (balance: data['balance'] as int, cost: data['cost'] as int);
  }

  Future<RevealedContact> revealContact(String id, int cost) async {
    final data = await _api.post<VenueJson>(
      '$_path/sites/$id/contact',
      body: {'expectedCost': cost},
    );
    return (
      phone: data['phone'] as String,
      email: null,
      spent: data['spent'] as int,
    );
  }

  Future<List<Venue>> hostSites() async => _rows(
    await _api.getList('$_path/host/sites'),
  ).map(Venue.fromJson).toList();

  Future<String> save(String path, String? id, VenueJson body) async {
    final data = id == null
        ? await _api.post<VenueJson>('$_path/host/$path', body: body)
        : await _api.put<VenueJson>('$_path/host/$path/$id', body: body);
    return data['id'] as String;
  }

  Future<void> request(String spaceId, VenueJson body) =>
      _api.post<VenueJson>('$_path/spaces/$spaceId/bookings', body: body);

  Future<void> block(String spaceId, VenueJson body) =>
      _api.post<VenueJson>('$_path/host/spaces/$spaceId/blocks', body: body);

  Future<({List<VenueBooking> items, bool more})> bookings(
    VenueBookingQuery query,
  ) async {
    final data = await _api.get<VenueJson>(
      '$_path/${query.host ? 'host/' : ''}bookings',
      query: {
        'page': query.page,
        if (query.status != null) 'status': query.status,
      },
    );
    return (
      items: _rows(data['items']).map(VenueBooking.fromJson).toList(),
      more: data['more'] as bool,
    );
  }

  Future<void> decide(String id, String action, bool host) =>
      _api.post<VenueJson>(
        host
            ? '$_path/host/bookings/$id/decision'
            : '$_path/bookings/$id/cancel',
        body: host ? {'action': action} : null,
      );
}
