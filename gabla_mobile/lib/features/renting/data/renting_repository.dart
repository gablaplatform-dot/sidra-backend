import '../../../core/network/api_client.dart';
import '../../shop/domain/product.dart';

/// Backs the Renting module's search - see `ListingService#searchRentals`
/// (`src/services/listing.service.js`) on the backend.
class RentalSearchResult {
  const RentalSearchResult({
    required this.items,
    required this.total,
    required this.page,
    required this.pages,
  });
  final List<Product> items;
  final int total, page, pages;
}

class RentingRepository {
  RentingRepository(this._client);

  final ApiClient _client;

  Future<RentalSearchResult> search({
    double? lat,
    double? lng,
    double? radiusKm,
    String? q,
    String? propertyType,
    bool? furnished,
    int? minBedrooms,
    int? minBathrooms,
    List<String>? amenities,
    double? minPrice,
    double? maxPrice,
    String sort = 'newest',
    int page = 1,
    int limit = 20,
  }) async {
    final data = await _client.get<Map<String, dynamic>>(
      '/listings/rentals/search',
      query: {
        if (lat != null) 'lat': lat,
        if (lng != null) 'lng': lng,
        if (radiusKm != null) 'radiusKm': radiusKm,
        if (q != null && q.isNotEmpty) 'q': q,
        if (propertyType != null) 'propertyType': propertyType,
        if (furnished != null) 'furnished': furnished,
        if (minBedrooms != null) 'minBedrooms': minBedrooms,
        if (minBathrooms != null) 'minBathrooms': minBathrooms,
        if (amenities != null && amenities.isNotEmpty)
          'amenities': amenities.join(','),
        if (minPrice != null) 'minPrice': minPrice,
        if (maxPrice != null) 'maxPrice': maxPrice,
        'sort': sort,
        'page': page,
        'limit': limit,
      },
    );
    final items = (data['items'] as List? ?? [])
        .map((e) => Product.fromJson(Map<String, dynamic>.from(e)))
        .map(
          (p) => (p.customFields['neighbourhood'] as String?)?.isNotEmpty == true
              ? p.copyWith(district: p.customFields['neighbourhood'] as String)
              : p,
        )
        .toList();
    return RentalSearchResult(
      items: items,
      total: (data['total'] as num?)?.toInt() ?? items.length,
      page: (data['page'] as num?)?.toInt() ?? 1,
      pages: (data['pages'] as num?)?.toInt() ?? 1,
    );
  }
}
