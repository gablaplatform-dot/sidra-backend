import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/network_providers.dart';
import '../../auth/application/session_controller.dart';
import '../domain/guest_house.dart';

typedef StayQuery = ({String q, double? lat, double? lng, int page});

final guestHouseRepositoryProvider = Provider(
  (ref) => GuestHouseRepository(ref.watch(apiClientProvider)),
);

final guestHouseSearchProvider = FutureProvider.autoDispose
    .family<({List<StaySite> items, int total}), StayQuery>(
      (ref, query) => ref.watch(guestHouseRepositoryProvider).search(query),
    );

final guestHouseDetailsProvider = FutureProvider.autoDispose
    .family<StayDetails, String>((ref, id) {
      ref.watch(
        sessionControllerProvider.select(
          (session) => session.valueOrNull?.user.id,
        ),
      );
      return ref.watch(guestHouseRepositoryProvider).details(id);
    });

final hostGuestHouseSitesProvider = FutureProvider.autoDispose<List<StaySite>>((
  ref,
) {
  ref.watch(
    sessionControllerProvider.select((session) => session.valueOrNull?.user.id),
  );
  return ref.watch(guestHouseRepositoryProvider).hostSites();
});

final guestHouseBookingsProvider = FutureProvider.autoDispose
    .family<({List<StayBooking> items, int total}), ({bool host, int page})>((
      ref,
      query,
    ) {
      ref.watch(
        sessionControllerProvider.select(
          (session) => session.valueOrNull?.user.id,
        ),
      );
      return ref
          .watch(guestHouseRepositoryProvider)
          .bookings(query.host, query.page);
    });

class GuestHouseRepository {
  GuestHouseRepository(this._api);

  final ApiClient _api;
  static const _path = '/guest-houses';

  Future<({List<StaySite> items, int total})> search(StayQuery query) async {
    final data = await _api.get<Map<String, dynamic>>(
      '$_path/sites',
      query: {
        if (query.q.isNotEmpty) 'q': query.q,
        if (query.lat != null) 'lat': query.lat,
        if (query.lng != null) 'lng': query.lng,
        'page': query.page,
      },
    );
    return (
      items: stayMaps(data['items']).map(StaySite.fromJson).toList(),
      total: data['total'] as int,
    );
  }

  Future<StayDetails> details(String id) async => StayDetails.fromJson(
    await _api.get<Map<String, dynamic>>('$_path/sites/$id'),
  );

  Future<int> open(String id, int cost) async {
    final result = await _api.post<Map<String, dynamic>>(
      '$_path/sites/$id/open',
      body: {'expectedCost': cost},
    );
    return result['spent'] as int;
  }

  Future<List<StaySite>> hostSites() async => stayMaps(
    await _api.getList('$_path/host/sites'),
  ).map(StaySite.fromJson).toList();

  Future<void> saveSite(String? id, Map<String, dynamic> body) async {
    if (id == null) {
      await _api.post<Map<String, dynamic>>('$_path/host/sites', body: body);
    } else {
      await _api.put<Map<String, dynamic>>('$_path/host/sites/$id', body: body);
    }
  }

  Future<void> saveRoom(
    String siteId,
    String? roomId,
    Map<String, dynamic> body,
  ) async {
    final path = '$_path/host/sites/$siteId/rooms';
    if (roomId == null) {
      await _api.post<Map<String, dynamic>>(path, body: body);
    } else {
      await _api.put<Map<String, dynamic>>('$path/$roomId', body: body);
    }
  }

  Future<void> book(String id, Map<String, dynamic> body) async {
    await _api.post<Map<String, dynamic>>(
      '$_path/sites/$id/bookings',
      body: body,
    );
  }

  Future<({List<StayBooking> items, int total})> bookings(
    bool host,
    int page,
  ) async {
    final data = await _api.get<Map<String, dynamic>>(
      '$_path/${host ? 'host/' : ''}bookings',
      query: {'page': page},
    );
    return (
      items: stayMaps(data['items']).map(StayBooking.fromJson).toList(),
      total: data['total'] as int,
    );
  }

  Future<void> respond(String id, bool host, String action) async {
    await _api.post<Map<String, dynamic>>(
      '$_path/${host ? 'host/' : ''}bookings/$id/${host ? 'decision' : 'cancel'}',
      body: host ? {'action': action} : null,
    );
  }
}
