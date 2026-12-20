import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/network_providers.dart';
import '../auth/application/session_controller.dart';
import '../coins/contact_quote.dart';

const educationRoot = '/services/education';
const educationManageRoot = '/profile/services/education';
typedef EducationJson = Map<String, dynamic>;

enum InstitutionType {
  school('School', 'Schools'),
  college('College', 'Colleges'),
  university('University', 'Universities'),
  training('Training centre', 'Training centres'),
  other('Other institution', 'Other institutions');

  const InstitutionType(this.label, this.plural);
  final String label, plural;
}

class Institution {
  Institution.fromJson(EducationJson json)
    : id = json['id'] as String,
      name = json['name'] as String,
      address = json['address'] as String,
      type = InstitutionType.values.byName(json['type'] as String),
      info = json['info'] as String? ?? '',
      photos = (json['photos'] as List<dynamic>).cast<String>(),
      lat = (json['lat'] as num?)?.toDouble(),
      lng = (json['lng'] as num?)?.toDouble(),
      fromUgx = json['fromUgx'] as int?,
      courseCount =
          (json['courseCount'] ?? (json['_count'] as Map?)?['courses'])
              as int? ??
          0,
      contactPhone = json['contactPhone'] as String?,
      contactEmail = json['contactEmail'] as String?,
      hasContact = json['hasContact'] as bool? ?? false,
      active = json['active'] as bool? ?? true,
      courses = (json['courses'] as List? ?? const [])
          .cast<EducationJson>()
          .map(EducationCourse.fromJson)
          .toList();

  final String id, name, address, info;
  final InstitutionType type;
  final List<String> photos;
  final double? lat, lng;
  final String? contactPhone, contactEmail;
  final int? fromUgx;
  final int courseCount;
  final List<EducationCourse> courses;
  final bool hasContact, active;
}

class EducationCourse {
  EducationCourse.fromJson(EducationJson json)
    : id = json['id'] as String,
      name = json['name'] as String,
      description = json['description'] as String,
      costUgx = json['costUgx'] as int,
      duration = json['duration'] as String?,
      active = json['active'] as bool? ?? true;

  final String id, name, description;
  final int costUgx;
  final String? duration;
  final bool active;
}

typedef EducationSearch = ({
  String query,
  InstitutionType? type,
  String location,
  int? maxCost,
  int page,
});
typedef EducationResults = ({List<Institution> items, int total, int pageSize});

final educationRepositoryProvider = Provider(
  (ref) => EducationRepository(ref.watch(apiClientProvider)),
);
final educationSearchProvider = FutureProvider.autoDispose
    .family<EducationResults, EducationSearch>(
      (ref, query) => ref.watch(educationRepositoryProvider).search(query),
    );
final educationDetailProvider = FutureProvider.autoDispose
    .family<Institution, String>(
      (ref, id) => ref.watch(educationRepositoryProvider).detail(id),
    );
final educationManagedProvider = FutureProvider.autoDispose<List<Institution>>((
  ref,
) {
  ref.watch(
    sessionControllerProvider.select((session) => session.valueOrNull?.user.id),
  );
  return ref.watch(educationRepositoryProvider).managed();
});
final educationManagedDetailProvider = FutureProvider.autoDispose
    .family<Institution, String>((ref, id) {
      ref.watch(
        sessionControllerProvider.select(
          (session) => session.valueOrNull?.user.id,
        ),
      );
      return ref.watch(educationRepositoryProvider).managedDetail(id);
    });
final educationContactProvider = FutureProvider.autoDispose
    .family<ContactQuote, String>((ref, id) {
      ref.watch(
        sessionControllerProvider.select(
          (session) => session.valueOrNull?.user.id,
        ),
      );
      return ref.watch(educationRepositoryProvider).quote(id);
    });

class EducationRepository {
  EducationRepository(this._api);
  final ApiClient _api;
  static const _sites = '/education/institutions';
  static const _manage = '/education/manage';

  Future<EducationResults> search(EducationSearch query) async {
    final data = await _api.get<EducationJson>(
      _sites,
      query: {
        'q': query.query,
        'location': query.location,
        'page': query.page,
        if (query.type case final type?) 'type': type.name,
        'maxCost': ?query.maxCost,
      },
    );
    return (
      items: (data['items'] as List)
          .cast<EducationJson>()
          .map(Institution.fromJson)
          .toList(),
      total: data['total'] as int,
      pageSize: data['pageSize'] as int,
    );
  }

  Future<Institution> detail(String id) async =>
      Institution.fromJson(await _api.get<EducationJson>('$_sites/$id'));

  Future<List<Institution>> managed() async => (await _api.getList(
    _manage,
  )).cast<EducationJson>().map(Institution.fromJson).toList();

  Future<Institution> managedDetail(String id) async =>
      Institution.fromJson(await _api.get<EducationJson>('$_manage/$id'));

  Future<String> saveInstitution(String? id, EducationJson body) async {
    final data = id == null
        ? await _api.post<EducationJson>(_manage, body: body)
        : await _api.put<EducationJson>('$_manage/$id', body: body);
    return data['id'] as String;
  }

  Future<void> saveCourse(
    String institutionId,
    String? id,
    EducationJson body,
  ) async {
    final path = '$_manage/$institutionId/courses';
    if (id == null) {
      await _api.post<EducationJson>(path, body: body);
    } else {
      await _api.put<EducationJson>('$path/$id', body: body);
    }
  }

  Future<ContactQuote> quote(String id) async {
    final data = await _api.get<EducationJson>('$_sites/$id/contact');
    return (balance: data['balance'] as int, cost: data['cost'] as int);
  }

  Future<RevealedContact> reveal(String id, int cost) async {
    final data = await _api.post<EducationJson>(
      '$_sites/$id/contact',
      body: {'expectedCost': cost},
    );
    return (
      phone: data['phone'] as String?,
      email: data['email'] as String?,
      spent: data['spent'] as int,
    );
  }
}
