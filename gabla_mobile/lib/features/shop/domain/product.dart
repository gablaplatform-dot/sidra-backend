import '../../../core/utils/display_labels.dart';
import '../../../core/utils/parsing.dart';
import '../../services/domain/add_on.dart';
import '../../services/domain/booking_config.dart';

/// A listing shown in the shop (type `product`) or services (type
/// `service`). Mirrors `mapProductDto` in
/// `public_app/src/lib/shopMappers.js`, but keeps raw numeric/UGX values
/// instead of pre-formatted strings - formatting is a presentation concern
/// here (see `core/utils/money.dart`).
class Product {
  const Product({
    required this.id,
    required this.name,
    required this.price,
    this.originalPrice,
    this.discountPercent,
    this.isNew = false,
    this.isRental = false,
    this.soldCount = 0,
    this.description,
    this.distanceKm,
    this.providerId,
    this.providerName,
    this.imageUrl,
    this.gallery = const [],
    this.bookable = false,
    this.bookingMode,
    this.type = 'product',
    this.categoryId,
    this.district,
    this.createdAt,
    this.customFields = const {},
    this.onlinePaymentEnabled = true,
    this.providerOnlinePaymentsEnabled = true,
    this.booking,
    this.items = const [],
    this.lat,
    this.lng,
    this.address,
  });

  factory Product.fromJson(Map<String, dynamic> json) {
    final media = json['media'];
    String? image;
    List<String> gallery = const [];
    if (media is Map) {
      image = media['imageUrl'] as String?;
      gallery = (media['gallery'] as List?)?.cast<String>() ?? const [];
      image ??= gallery.isNotEmpty ? gallery.first : null;
    } else if (media is String) {
      image = media;
    }
    final provider = json['provider'] as Map<String, dynamic>?;
    return Product(
      type: json['type'] as String? ?? 'product',
      categoryId:
          (json['productCategoryId'] ?? json['serviceCategoryId']) as String?,
      district: provider?['district'] as String?,
      createdAt: DateTime.tryParse(json['createdAt']?.toString() ?? ''),
      customFields: Map<String, dynamic>.from(
        json['customFields'] as Map? ?? {},
      ),
      onlinePaymentEnabled: json['onlinePaymentEnabled'] != false,
      providerOnlinePaymentsEnabled:
          provider?['onlinePaymentsEnabled'] != false,
      id: json['id'] as String,
      name: entityDisplayName(json['name'], ids: [json['id']]) ?? 'Product',
      price: asDouble(json['price']),
      originalPrice: asNum(json['originalPrice'])?.toDouble(),
      discountPercent: asInt(json['discountPercent']),
      isNew: json['isNew'] as bool? ?? false,
      isRental: json['isRental'] == true,
      soldCount: asInt(json['soldCount']) ?? 0,
      description: json['description'] as String?,
      distanceKm: asNum(json['distanceKm'])?.toDouble(),
      providerId: provider?['id'] as String? ?? json['providerId'] as String?,
      providerName: entityDisplayName(
        provider?['businessName'],
        ids: [provider?['id'], json['providerId']],
      ),
      imageUrl: image,
      gallery: gallery,
      bookable:
          json['bookable'] as bool? ??
          (json['bookingMode'] != null &&
              json['bookingMode'] != 'none' &&
              json['booking'] != null),
      bookingMode: json['bookingMode'] as String?,
      booking: json['booking'] != null
          ? BookingConfig.fromJson(json['booking'] as Map<String, dynamic>)
          : null,
      items: (json['items'] as List? ?? [])
          .whereType<Map>()
          .map((v) => AddOn.fromJson(Map<String, dynamic>.from(v)))
          .toList(),
      lat: asNum(json['lat'])?.toDouble(),
      lng: asNum(json['lng'])?.toDouble(),
      address: json['address'] as String?,
    );
  }

  final String type;
  final bool isRental;
  final String? categoryId, district;
  final DateTime? createdAt;
  final Map<String, dynamic> customFields;
  final bool onlinePaymentEnabled, providerOnlinePaymentsEnabled;
  List<String> get images => {
    ...[imageUrl].whereType<String>().where((s) => s.isNotEmpty),
    ...gallery.where((s) => s.isNotEmpty),
  }.toList();
  bool get canPayOnline =>
      type == 'product' &&
      onlinePaymentEnabled &&
      providerOnlinePaymentsEnabled;
  final String id;
  final String name;
  final double price;
  final double? originalPrice;
  final int? discountPercent;
  final bool isNew;
  final int soldCount;
  final String? description;
  final double? distanceKm;
  final String? providerId;
  final String? providerName;
  final String? imageUrl;
  final List<String> gallery;
  final bool bookable;

  /// `"instant"` or a request-based mode - affects copy only, not the
  /// `POST /bookings` payload.
  final String? bookingMode;
  final BookingConfig? booking;

  /// The add-ons a customer can pick when booking this listing.
  final List<AddOn> items;

  /// A listing's own location (e.g. a Renting house) - distinct from its
  /// provider's office/base. Null for every listing kind except Renting.
  final double? lat, lng;
  final String? address;

  bool get isOnSale => originalPrice != null && originalPrice! > price;

  /// Used by the Renting module's search results, where the card's location
  /// line should read the listing's own neighbourhood rather than the
  /// agent's one registered district (an agent can list across several).
  Product copyWith({String? district}) => Product(
    id: id,
    name: name,
    price: price,
    originalPrice: originalPrice,
    discountPercent: discountPercent,
    isNew: isNew,
    soldCount: soldCount,
    description: description,
    distanceKm: distanceKm,
    providerId: providerId,
    providerName: providerName,
    imageUrl: imageUrl,
    gallery: gallery,
    bookable: bookable,
    bookingMode: bookingMode,
    type: type,
    categoryId: categoryId,
    district: district ?? this.district,
    createdAt: createdAt,
    customFields: customFields,
    onlinePaymentEnabled: onlinePaymentEnabled,
    providerOnlinePaymentsEnabled: providerOnlinePaymentsEnabled,
    booking: booking,
    items: items,
    lat: lat,
    lng: lng,
    address: address,
  );
}

