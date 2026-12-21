import '../../../core/network/api_exception.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../shop/domain/product.dart';
import '../data/renting_repository.dart';

final rentingRepositoryProvider = Provider<RentingRepository>(
  (ref) => RentingRepository(ref.watch(apiClientProvider)),
);

/// The "Renting" ServiceCategory's id - looked up by name (like the backend's
/// own `ListingService#_rentingCategoryIds`) rather than hardcoded, since the
/// category is created once per environment by `scripts/create-renting-category.mjs`.
///
/// Reads the provider-facing `/service-categories/mine` tree, not the public
/// `/service-categories` list: the public list hides any category with no
/// approved listings yet, which would make this resolve to null for the very
/// first Renting listing ever created. `/mine` never hides empty categories.
final rentingCategoryIdProvider = FutureProvider<String?>((ref) async {
  final tree = await ref.watch(apiClientProvider).getList('/service-categories/mine');
  String? find(List items) {
    for (final raw in items) {
      final node = Map<String, dynamic>.from(raw as Map);
      if (node['name'] == 'Renting') return node['id'] as String?;
      final found = find(node['children'] as List? ?? []);
      if (found != null) return found;
    }
    return null;
  }

  return find(tree);
});

class RentingFilters {
  const RentingFilters({
    this.q = '',
    this.lat,
    this.lng,
    this.radiusKm,
    this.propertyType,
    this.furnished,
    this.minBedrooms,
    this.amenities = const [],
    this.minPrice,
    this.maxPrice,
    this.sort = 'newest',
  });
  final String q;
  final double? lat, lng, radiusKm;
  final String? propertyType;
  final bool? furnished;
  final int? minBedrooms;
  final List<String> amenities;
  final double? minPrice, maxPrice;
  final String sort;

  int get activeCount => [
    propertyType != null,
    furnished != null,
    minBedrooms != null,
    amenities.isNotEmpty,
    minPrice != null,
    maxPrice != null,
  ].where((x) => x).length;

  RentingFilters copyWith({
    String? q,
    double? lat,
    double? lng,
    double? radiusKm,
    String? propertyType,
    bool? furnished,
    int? minBedrooms,
    List<String>? amenities,
    double? minPrice,
    double? maxPrice,
    String? sort,
    bool clearGeo = false,
    bool clearPropertyType = false,
    bool clearFurnished = false,
    bool clearMinBedrooms = false,
    bool clearMinPrice = false,
    bool clearMaxPrice = false,
  }) => RentingFilters(
    q: q ?? this.q,
    lat: clearGeo ? null : (lat ?? this.lat),
    lng: clearGeo ? null : (lng ?? this.lng),
    radiusKm: clearGeo ? null : (radiusKm ?? this.radiusKm),
    propertyType: clearPropertyType ? null : (propertyType ?? this.propertyType),
    furnished: clearFurnished ? null : (furnished ?? this.furnished),
    minBedrooms: clearMinBedrooms ? null : (minBedrooms ?? this.minBedrooms),
    amenities: amenities ?? this.amenities,
    minPrice: clearMinPrice ? null : (minPrice ?? this.minPrice),
    maxPrice: clearMaxPrice ? null : (maxPrice ?? this.maxPrice),
    sort: sort ?? this.sort,
  );
}

class RentingSearchState {
  const RentingSearchState({
    this.filters = const RentingFilters(),
    this.items = const [],
    this.total = 0,
    this.page = 1,
    this.pages = 1,
    this.loading = true,
    this.error,
  });
  final RentingFilters filters;
  final List<Product> items;
  final int total, page, pages;
  final bool loading;
  final String? error;
  bool get hasMore => page < pages;

  RentingSearchState copyWith({
    RentingFilters? filters,
    List<Product>? items,
    int? total,
    int? page,
    int? pages,
    bool? loading,
    String? error,
  }) => RentingSearchState(
    filters: filters ?? this.filters,
    items: items ?? this.items,
    total: total ?? this.total,
    page: page ?? this.page,
    pages: pages ?? this.pages,
    loading: loading ?? this.loading,
    error: error,
  );
}

class RentingSearchController extends Notifier<RentingSearchState> {
  @override
  RentingSearchState build() {
    Future.microtask(_run);
    return const RentingSearchState();
  }

  Future<void> _run({bool append = false}) async {
    final f = state.filters;
    state = state.copyWith(loading: true, error: null);
    try {
      final result = await ref.read(rentingRepositoryProvider).search(
        lat: f.lat,
        lng: f.lng,
        radiusKm: f.radiusKm,
        q: f.q,
        propertyType: f.propertyType,
        furnished: f.furnished,
        minBedrooms: f.minBedrooms,
        amenities: f.amenities,
        minPrice: f.minPrice,
        maxPrice: f.maxPrice,
        sort: f.sort,
        page: append ? state.page + 1 : 1,
      );
      state = state.copyWith(
        items: append ? [...state.items, ...result.items] : result.items,
        total: result.total,
        page: result.page,
        pages: result.pages,
        loading: false,
      );
    } catch (e) {
      state = state.copyWith(loading: false, error: friendlyErrorMessage(e));
    }
  }

  void applyFilters(RentingFilters Function(RentingFilters) update) {
    state = state.copyWith(filters: update(state.filters));
    _run();
  }

  void search(String q) => applyFilters((f) => f.copyWith(q: q, clearGeo: true));

  void nearMe(double lat, double lng) => applyFilters(
    (f) => f.copyWith(lat: lat, lng: lng, radiusKm: 10, q: '', sort: 'nearest'),
  );

  void loadMore() {
    if (!state.hasMore || state.loading) return;
    _run(append: true);
  }

  void retry() => _run();
}

final rentingSearchProvider =
    NotifierProvider<RentingSearchController, RentingSearchState>(
      RentingSearchController.new,
    );
