import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/network_providers.dart';
import '../auth/application/session_controller.dart';

const professionalRoot = '/services/professionals';
const professionalManageRoot = '/profile/services/professionals';

String professionalPath(String id) => '$professionalRoot/profile/$id';

typedef Json = Map<String, dynamic>;
List<Json> _objects(Object? json) => (json as List).cast<Json>();
List<String> _strings(Object? json) =>
    (json as List? ?? const []).cast<String>();

class ProfessionCategory {
  ProfessionCategory.fromJson(Json json)
    : key = json['key'] as String,
      name = json['name'] as String,
      count = json['count'] as int;

  final String key, name;
  final int count;
}

class Professional {
  Professional.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      profession = json['profession'] as String,
      location = json['location'] as String,
      photo = json['photo'] as String,
      bio = json['bio'] as String? ?? '',
      phone = json['phone'] as String?,
      showGallery = json['showGallery'] as bool? ?? false,
      active = json['active'] as bool? ?? true,
      gallery = _strings(json['gallery']),
      services = json['services'] == null
          ? const []
          : _objects(json['services']).map(ProfessionalOffer.fromJson).toList();

  final String id, name, profession, location, photo, bio;
  final String? phone;
  final bool showGallery, active;
  final List<String> gallery;
  final List<ProfessionalOffer> services;
}

class ProfessionalOffer {
  ProfessionalOffer.fromJson(Json json)
    : id = json['id'] as String,
      name = json['name'] as String,
      priceUgx = json['priceUgx'] as int,
      description = json['description'] as String,
      photos = _strings(json['photos']),
      active = json['active'] as bool? ?? true,
      profile = json['profile'] == null
          ? null
          : Professional.fromJson(json['profile'] as Json);

  final String id, name, description;
  final int priceUgx;
  final bool active;
  final List<String> photos;
  final Professional? profile;
}

class ProfessionalSearch {
  ProfessionalSearch.fromJson(Json json)
    : order = _strings(json['order']),
      categories = _objects(
        json['categories'],
      ).map(ProfessionCategory.fromJson).toList(),
      profiles = _objects(
        json['professionals'],
      ).map(Professional.fromJson).toList(),
      offers = _objects(
        json['services'],
      ).map(ProfessionalOffer.fromJson).toList();

  final List<String> order;
  final List<ProfessionCategory> categories;
  final List<Professional> profiles;
  final List<ProfessionalOffer> offers;

  bool get isEmpty => categories.isEmpty && profiles.isEmpty && offers.isEmpty;
}

typedef ProfessionalQuery = ({String text, bool enhance});
typedef ProfessionalPage = ({List<Professional> items, bool more});
typedef ProfessionalDirectoryVisit = ({int seed, int rotation});

// Keep a shuffled order per profession for this app session.
final professionalDirectoryVisitsProvider = Provider(
  (ref) => <String, ProfessionalDirectoryVisit>{},
);
typedef ContactQuote = ({int balance, int cost});
typedef RevealedContact = ({String phone, int spent});

final professionalRepositoryProvider = Provider(
  (ref) => ProfessionalRepository(ref.watch(apiClientProvider)),
);

final professionalSearchProvider = FutureProvider.autoDispose
    .family<ProfessionalSearch, ProfessionalQuery>(
      (ref, query) => ref.watch(professionalRepositoryProvider).search(query),
    );

final professionalDirectoryProvider = FutureProvider.autoDispose
    .family<
      ProfessionalPage,
      ({String key, int page, ProfessionalDirectoryVisit visit})
    >(
      (ref, query) => ref
          .watch(professionalRepositoryProvider)
          .directory(query.key, query.page, query.visit),
    );

final professionalProfileProvider = FutureProvider.autoDispose
    .family<Professional, String>(
      (ref, id) => ref.watch(professionalRepositoryProvider).profile(id),
    );

final professionalContactProvider = FutureProvider.autoDispose
    .family<ContactQuote, String>((ref, id) {
      ref.watch(
        sessionControllerProvider.select(
          (session) => session.valueOrNull?.user.id,
        ),
      );
      return ref.watch(professionalRepositoryProvider).quote(id);
    });

final professionOptionsProvider = FutureProvider.autoDispose<List<String>>(
  (ref) => ref.watch(professionalRepositoryProvider).options(),
);

final managedProfessionalsProvider =
    FutureProvider.autoDispose<List<Professional>>((ref) {
      ref.watch(
        sessionControllerProvider.select(
          (session) => session.valueOrNull?.user.id,
        ),
      );
      return ref.watch(professionalRepositoryProvider).managed();
    });

class ProfessionalRepository {
  ProfessionalRepository(this._api);

  final ApiClient _api;
  static const _path = '/professionals';

  Future<List<String>> options() async =>
      (await _api.getList('$_path/professions')).cast<String>();

  Future<ProfessionalSearch> search(ProfessionalQuery query) async =>
      ProfessionalSearch.fromJson(
        await _api.get<Json>(
          '$_path/search',
          query: {'q': query.text, 'enhance': query.enhance},
        ),
      );

  Future<ProfessionalPage> directory(
    String key,
    int page,
    ProfessionalDirectoryVisit visit,
  ) async {
    final data = await _api.get<Json>(
      '$_path/directory',
      query: {
        'profession': key,
        'page': page,
        'seed': visit.seed,
        'rotation': visit.rotation,
      },
    );
    return (
      items: _objects(data['items']).map(Professional.fromJson).toList(),
      more: data['more'] as bool,
    );
  }

  Future<Professional> profile(String id) async =>
      Professional.fromJson(await _api.get<Json>('$_path/profiles/$id'));

  Future<ContactQuote> quote(String id) async {
    final data = await _api.get<Json>('$_path/profiles/$id/contact');
    return (balance: data['balance'] as int, cost: data['cost'] as int);
  }

  Future<RevealedContact> reveal(String id, int cost) async {
    final data = await _api.post<Json>(
      '$_path/profiles/$id/contact',
      body: {'expectedCost': cost},
    );
    return (phone: data['phone'] as String, spent: data['spent'] as int);
  }

  Future<List<Professional>> managed() async => _objects(
    await _api.getList('$_path/manage'),
  ).map(Professional.fromJson).toList();

  Future<Professional> saveProfile(String? id, Json body) async =>
      Professional.fromJson(
        id == null
            ? await _api.post<Json>('$_path/manage', body: body)
            : await _api.put<Json>('$_path/manage/$id', body: body),
      );

  Future<void> saveOffer(String profileId, String? id, Json body) async {
    final path = '$_path/manage/$profileId/services';
    if (id == null) {
      await _api.post<Json>(path, body: body);
    } else {
      await _api.put<Json>('$path/$id', body: body);
    }
  }
}
