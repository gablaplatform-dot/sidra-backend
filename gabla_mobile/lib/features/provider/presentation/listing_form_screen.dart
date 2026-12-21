import '../../../core/network/api_exception.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/media/media_upload_button.dart';
import '../../../core/media/sound_video_screen.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/form_wizard.dart';
import '../../renting/application/geofence.dart';
import '../../renting/application/provider_rentals.dart';
import '../../renting/listing_role.dart';
import '../../../core/theme/form_style.dart';
import '../../ride/data/device_location_service.dart';
import '../../ride/domain/ride_location.dart';
import '../../shop/application/commerce_providers.dart';
import '../../shop/presentation/commerce_widgets.dart';
import '../../workspace/application/workspace_providers.dart';
import '../../workspace/presentation/custom_field_input.dart';

// The Renting category's listings are tied to a specific property, not just the provider's
// office/base - see ListingService#searchRentals on the backend.
const _rentingCategoryName = 'Renting';
const _rentalCostFields = {
  'deposit',
  'advanceMonths',
  'otherFees',
  'feesNote',
  'availableFrom',
};
const _rentalSteps = [
  (
    'Describe the property',
    'Tell renters what kind of home it is and what’s included.',
  ),
  (
    'Confirm the location',
    'Use your current location while you’re at the property.',
  ),
  (
    'Take property photos',
    'Start with a clear cover photo. Add more angles if you like.',
  ),
  ('Set the rent', 'Set the monthly rent and any costs or move-in details.'),
];

final listingFormDataProvider =
    FutureProvider.family<Map<String, dynamic>, String?>((ref, id) async {
      final api = ref.watch(apiClientProvider);
      final results = await Future.wait([
        api
            .getList(
              '/product-categories/mine',
              query: {if (id != null) 'listingId': id},
            )
            .catchError((Object e) {
              if (e is ApiException && e.statusCode == 404)
                return api.getList('/product-categories');
              throw e;
            }),
        api.getList(
          '/service-categories/mine',
          query: {if (id != null) 'listingId': id},
        ),
        api.get<Map<String, dynamic>>('/providers/me'),
        api.getList('/shop-categories/mine'),
        if (id != null) api.getList('/listings/me', query: {'limit': 100}),
      ]);
      return {
        'products': results[0],
        'services': results[1],
        'provider': results[2],
        'collections': results[3],
        'listing': id == null
            ? null
            : (results[4] as List)
                  .cast<Map>()
                  .where((m) => m['id'] == id)
                  .firstOrNull,
      };
    });

final rentalListingFormDataProvider = FutureProvider.autoDispose
    .family<Map<String, dynamic>, String?>((ref, id) async {
      final categoryRequest = ref.watch(providerRentalCategoryProvider.future);
      final providerRequest = ref.watch(
        workspaceDataProvider('/providers/me').future,
      );
      final rentalsRequest = id == null
          ? null
          : ref.watch(providerRentalsProvider.future);
      final category = await categoryRequest;
      final provider = await providerRequest;
      final rentals = await rentalsRequest ?? const <Map<String, dynamic>>[];
      return {
        'products': const [],
        'services': [if (category != null) category],
        'collections': const [],
        'provider': provider,
        'listing': rentals.where((row) => row['id'] == id).firstOrNull,
      };
    });

class ListingFormScreen extends ConsumerStatefulWidget {
  const ListingFormScreen({
    super.key,
    this.listingId,
    this.initialType,
    this.initialCategoryId,
    this.rentalOnly = false,
  });
  final String? initialType;
  final String? listingId;
  final String? initialCategoryId;
  final bool rentalOnly;
  @override
  ConsumerState<ListingFormScreen> createState() => _ListingFormScreenState();
}

class _ListingFormScreenState extends ConsumerState<ListingFormScreen> {
  final _form = GlobalKey<FormState>();
  int _rentalStep = 0;
  final _name = TextEditingController(),
      _description = TextEditingController(),
      _price = TextEditingController(),
      _original = TextEditingController(),
      _discount = TextEditingController(),
      _inventory = TextEditingController(),
      _sku = TextEditingController();
  String _kind = 'product';
  String _bookingMode = 'none';
  String? _category, _collection, _image;
  List<String> _gallery = [];
  RideLocation? _propertyLocation, _detectedLocation;
  bool _locating = false, _uploadingPhoto = false;
  String? _locationError;
  Map<String, dynamic> _answers = {},
      _booking = {
        'unit': 'hour',
        'advanceDays': 90,
        'minUnits': 1,
        'maxUnits': 12,
        'inventory': 1,
        'capacity': 1,
        'depositPercent': 0,
      };
  bool _ready = false,
      _busy = false,
      _isNew = false,
      _featured = false,
      _online = true;
  String? _error;
  @override
  void dispose() {
    for (final c in [
      _name,
      _description,
      _price,
      _original,
      _discount,
      _inventory,
      _sku,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>> _flatten(
    List<dynamic> nodes, [
    String prefix = '',
  ]) => [
    for (final raw in nodes) ...[
      {
        ...Map<String, dynamic>.from(raw),
        'displayName': '$prefix${raw['name']}',
      },
      ..._flatten(raw['children'] as List? ?? [], '$prefix${raw['name']} / '),
    ],
  ];

  // Renting listings are location-verified, not location-picked: the app reads the device's own
  // GPS and the provider only confirms it, so a listing can never be pinned somewhere the provider
  // isn't actually standing - this is the anti-fraud anchor every photo and the final submit check
  // against.
  Future<void> _detectLocation() async {
    setState(() {
      _locating = true;
      _locationError = null;
    });
    try {
      final position = await currentDevicePosition();
      final located = await const DeviceLocationService().locationAt(
        position.latitude,
        position.longitude,
      );
      if (mounted) setState(() => _detectedLocation = located);
    } catch (e) {
      if (mounted) setState(() => _locationError = friendlyErrorMessage(e, fallback: 'We couldn’t find this location. Check location settings and try again.'));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<String> _uploadCapturedPhoto(
    XFile file, {
    required String folder,
  }) async {
    final bytes = await file.readAsBytes();
    if (bytes.length > 12 * 1024 * 1024) {
      throw const UserFacingException('Choose a photo smaller than 12 MB.');
    }
    final api = ref.read(apiClientProvider);
    final uploaded = await api.uploadMedia(
      bytes,
      filename: file.name,
      contentType: 'image/jpeg',
      folder: folder,
    );
    final url = uploaded['publicUrl'] as String?;
    if (url == null)
      throw StateError('Upload did not return a public media URL.');
    await api.post(
      '/storage/assets',
      body: {
        'key': uploaded['key'],
        'url': url,
        'mimeType': 'image/jpeg',
        'size': bytes.length,
        'kind': 'image',
        'metadata': {'scope': folder},
      },
    );
    return url;
  }

  // Every Renting photo is taken live, never chosen from the gallery, and checked against the
  // confirmed property location before the camera even opens - a gallery photo or one taken
  // elsewhere proves nothing about where the provider actually is.
  Future<void> _captureRentingPhoto({required bool cover}) async {
    final anchor = _propertyLocation;
    if (anchor == null || _uploadingPhoto) return;
    setState(() {
      _error = null;
      _uploadingPhoto = true;
    });
    try {
      final check = await checkRentingGeofence(anchor.lat, anchor.lng);
      if (!mounted) return;
      if (!check.withinRange) {
        setState(
          () => _error =
              'You’re about ${check.distanceMeters.round()} m from the confirmed location. Return to the property to take photos.',
        );
        return;
      }
      final file = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 90,
        maxWidth: 1920,
      );
      if (file == null || !mounted) return;
      final url = await _uploadCapturedPhoto(
        file,
        folder: cover ? 'renting-cover' : 'renting-gallery',
      );
      if (!mounted) return;
      setState(() {
        if (cover) {
          _image = url;
        } else {
          _gallery.add(url);
        }
      });
    } catch (error) {
      if (mounted) setState(() => _error = friendlyErrorMessage(error));
    } finally {
      if (mounted) setState(() => _uploadingPhoto = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.listingId;
    final dataProvider = widget.rentalOnly
        ? rentalListingFormDataProvider(id)
        : listingFormDataProvider(id);
    return Scaffold(
      appBar: CommerceAppBar(
        title: widget.rentalOnly
            ? (id == null ? 'Add rental' : 'Edit rental')
            : (id == null ? 'Create listing' : 'Edit listing'),
      ),
      body: AsyncValueView(
        value: ref.watch(dataProvider),
        onRetry: () => ref.invalidate(dataProvider),
        loading: widget.rentalOnly
            ? FormWizard(
                step: 0,
                totalSteps: _rentalSteps.length,
                title: _rentalSteps.first.$1,
                description: _rentalSteps.first.$2,
                children: const [PageLoadingPlaceholder(rows: 3)],
                actionLabel: 'Next',
                busy: true,
                onNext: () {},
              )
            : null,
        data: (context, data) {
          final rentalCategory = widget.rentalOnly
              ? workspaceItems(data['services']).firstOrNull
              : null;
          if (widget.rentalOnly && rentalCategory == null) {
            return const Center(
              child: CommerceEmpty(
                title: 'Rentals are unavailable',
                message: 'The Renting category could not be found.',
              ),
            );
          }
          final listing = data['listing'] as Map?;
          if (!_ready) {
            if (widget.listingId != null && listing == null)
              return const CommerceEmpty(
                title: 'Listing not found',
                message:
                    'This listing may have been removed or belongs to another business.',
              );
            _name.text = '${listing?['name'] ?? ''}';
            _description.text = '${listing?['description'] ?? ''}';
            _price.text = '${listing?['price'] ?? ''}';
            _original.text = '${listing?['originalPrice'] ?? ''}';
            _discount.text = '${listing?['discountPercent'] ?? ''}';
            _inventory.text = '${listing?['inventory'] ?? ''}';
            _sku.text = '${listing?['sku'] ?? ''}';
            _kind =
                '${listing?['type'] ?? (widget.rentalOnly ? 'service' : widget.initialType) ?? ((data['products'] as List).isEmpty && (data['services'] as List).isNotEmpty ? 'service' : 'product')}';
            _category =
                (listing?['productCategoryId'] ?? listing?['serviceCategoryId'])
                    as String? ??
                (widget.listingId == null
                    ? (rentalCategory?['id'] as String? ??
                          widget.initialCategoryId)
                    : null);
            _collection = listing?['shopCategoryId'] as String?;
            _bookingMode = '${listing?['bookingMode'] ?? 'none'}';
            _booking = {..._booking, ...?listing?['booking'] as Map?};
            _answers = Map<String, dynamic>.from(
              listing?['customFields'] as Map? ?? {},
            );
            final media = listing?['media'] as Map? ?? {};
            _image = media['imageUrl'] as String?;
            _gallery = (media['gallery'] as List? ?? [])
                .map((v) => '$v')
                .toList();
            _featured = listing?['featured'] == true;
            _isNew = listing?['isNew'] == true;
            _online = listing?['onlinePaymentEnabled'] != false;
            final lat = listing?['lat'], lng = listing?['lng'];
            _propertyLocation = (lat is num && lng is num)
                ? RideLocation(
                    lat: lat.toDouble(),
                    lng: lng.toDouble(),
                    address: '${listing?['address'] ?? ''}',
                  )
                : null;
            _ready = true;
          }
          final tree =
              data[_kind == 'service' ? 'services' : 'products'] as List;
          final categories = _flatten(tree),
              node = findShopNode(tree, _category);
          final categoryFields =
              (node?['effectiveListingFields'] ?? node?['listingFields'] ?? [])
                  as List;
          final isRenting = node?['name'] == _rentingCategoryName;
          final fields = isRenting
              ? {
                  for (final field in categoryFields)
                    if (field['key'] != rentalListingRoleKey) field['key']: field,
                }.values.toList()
              : categoryFields;
          final collections = _flatten(data['collections'] as List);
          Widget section({required Widget child}) =>
              isRenting ? child : CommercePanel(child: child);
          final basics = section(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.initialType != 'product') ...[
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'product', label: Text('Product')),
                      ButtonSegment(value: 'service', label: Text('Service')),
                    ],
                    selected: {_kind},
                    onSelectionChanged: _busy
                        ? null
                        : (v) => setState(() {
                            _kind = v.first;
                            _rentalStep = 0;
                            _category = null;
                            _answers = {};
                          }),
                  ),
                  const SizedBox(height: 18),
                ],
                TextFormField(
                  controller: _name,
                  maxLength: 200,
                  decoration: const InputDecoration(labelText: 'Listing name'),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? 'Give your listing a name.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _description,
                  maxLines: 4,
                  maxLength: 5000,
                  decoration: const InputDecoration(labelText: 'Description'),
                ),
                DropdownButtonFormField<String>(
                  key: ValueKey(_kind),
                  initialValue: categories.any((c) => c['id'] == _category)
                      ? _category
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Category / subcategory',
                  ),
                  items: [
                    for (final c in categories)
                      DropdownMenuItem(
                        value: '${c['id']}',
                        enabled: (c['children'] as List? ?? const []).isEmpty,
                        child: Text(
                          '${c['displayName']}',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() {
                    _category = v;
                    _rentalStep = 0;
                    _answers = {};
                  }),
                  validator: (v) => v == null
                      ? 'Choose a category.'
                      : ((findShopNode(tree, v)?['children'] as List? ?? [])
                            .isNotEmpty)
                      ? 'Choose a subcategory within this group.'
                      : null,
                ),
                if (collections.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: DropdownButtonFormField<String>(
                      initialValue: _collection,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Your shop collection (optional)',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text('No collection'),
                        ),
                        for (final c in collections)
                          DropdownMenuItem(
                            value: '${c['id']}',
                            child: Text(
                              '${c['displayName']}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => _collection = v == '' ? null : v,
                    ),
                  ),
              ],
            ),
          );
          final colors = Theme.of(context).colorScheme;
          final location = Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: colors.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: CircleAvatar(
                    backgroundColor: colors.primary,
                    foregroundColor: colors.onPrimary,
                    child: Icon(
                      _propertyLocation == null
                          ? Icons.location_on_rounded
                          : Icons.check_rounded,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  _detectedLocation != null
                      ? 'We found you at: ${_detectedLocation!.address}'
                      : _propertyLocation != null
                      ? 'Confirmed: ${_propertyLocation!.address}'
                      : 'Turn on location access to confirm the address.',
                  style: _propertyLocation != null
                      ? const TextStyle(fontWeight: FontWeight.w600)
                      : null,
                ),
                if (_locationError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _locationError!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                if (_detectedLocation != null)
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: _locating
                              ? null
                              : () => setState(() => _detectedLocation = null),
                          child: const Text('Try again'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          onPressed: _locating
                              ? null
                              : () => setState(() {
                                  _propertyLocation = _detectedLocation;
                                  _detectedLocation = null;
                                  _error = null;
                                }),
                          child: const Text('Yes, this is the property'),
                        ),
                      ),
                    ],
                  )
                else
                  OutlinedButton.icon(
                    onPressed: _locating ? null : _detectLocation,
                    icon: _locating
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.my_location),
                    label: Text(
                      _locating
                          ? 'Finding you…'
                          : _propertyLocation == null
                          ? 'Detect my location'
                          : 'Re-detect my location',
                    ),
                  ),
              ],
            ),
          );
          final photos = <Widget>[
            if (_image != null)
              ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: SizedBox(height: 200, child: CommerceImage(_image)),
              ),
            ...[
              MediaUploadButton(
                video: false,
                label: 'Choose cover photo',
                onUploaded: (u) => setState(() => _image = u),
              ),
              MediaUploadButton(
                folder: 'listing-gallery',
                label: 'Add gallery photo or video',
                onUploaded: (u) => setState(() => _gallery.add(u)),
              ),
            ],
            Wrap(
              spacing: 8,
              children: [
                for (final u in _gallery)
                  InputChip(
                    avatar: Icon(
                      isVideoUrl(u)
                          ? Icons.videocam_outlined
                          : Icons.image_outlined,
                      size: 16,
                    ),
                    label: Text('Media ${_gallery.indexOf(u) + 1}'),
                    onDeleted: () => setState(() => _gallery.remove(u)),
                  ),
              ],
            ),
          ];
          final pricing = section(
            child: Column(
              children: [
                TextFormField(
                  controller: _price,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: _kind == 'service' && _bookingMode != 'none'
                        ? 'Price per ${_booking['unit']} (UGX)'
                        : 'Price (UGX)',
                  ),
                  validator: (v) =>
                      (v ?? '').isNotEmpty &&
                          (double.tryParse(v!) == null || double.parse(v) < 0)
                      ? 'Enter a valid price.'
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _original,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Original price (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _discount,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Discount % (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _inventory,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Stock quantity (optional)',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _sku,
                  decoration: const InputDecoration(
                    labelText: 'SKU (optional)',
                  ),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Mark as new'),
                  value: _isNew,
                  onChanged: (v) => setState(() => _isNew = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Featured listing'),
                  value: _featured,
                  onChanged: (v) => setState(() => _featured = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Accept online payment'),
                  value: _online,
                  onChanged: (v) => setState(() => _online = v),
                ),
              ],
            ),
          );
          Widget attributes(List visibleFields) => section(
            child: Column(
              children: [
                for (final raw in visibleFields)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: CustomFieldInput(
                      key: ValueKey('$_category-${raw['key']}'),
                      field: {
                        ...Map<String, dynamic>.from(raw),
                        if (isRenting && raw['key'] == 'bedrooms')
                          'label': 'Number of bedrooms',
                        if (isRenting && raw['key'] == 'bathrooms')
                          'label': 'Number of bathrooms',
                      },
                      separateLabel: isRenting,
                      value: _answers[raw['key']],
                      hintText: isRenting
                          ? const {
                              'bedrooms': 'e.g. 2',
                              'bathrooms': 'e.g. 1',
                              'neighbourhood': 'e.g. Ntinda',
                              'landmark': 'e.g. Near the market',
                              'deposit': 'e.g. 250000',
                              'advanceMonths': 'e.g. 1',
                              'otherFees': 'e.g. 50000',
                              'feesNote': 'Explain any additional charges',
                              'availableFrom': 'YYYY-MM-DD',
                            }[raw['key']]
                          : null,
                      showOptionsAsChips:
                          isRenting && raw['key'] == 'propertyType',
                      onChanged: (v) =>
                          setState(() => _answers['${raw['key']}'] = v),
                    ),
                  ),
              ],
            ),
          );
          if (isRenting) {
            final propertyFields = fields
                .where((field) => !_rentalCostFields.contains(field['key']))
                .toList();
            // Start with the property type even if the category schema changes order.
            final sortedPropertyFields = [
              ...propertyFields.where(
                (field) => field['key'] == 'propertyType',
              ),
              ...propertyFields.where(
                (field) => field['key'] != 'propertyType',
              ),
            ];
            final costFields = fields
                .where((field) => _rentalCostFields.contains(field['key']))
                .toList();
            return _rentalWizard(data['provider'] as Map, [
              [attributes(sortedPropertyFields)],
              [location],
              _rentalPhotos(),
              [
                GablaFormLabel(
                  label: 'Monthly rent (UGX)',
                  child: TextFormField(
                    controller: _price,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(hintText: 'e.g. 500000'),
                    validator: (value) {
                      final amount = double.tryParse(value?.trim() ?? '');
                      return amount == null || !amount.isFinite || amount <= 0
                          ? 'Enter a monthly rent greater than zero.'
                          : null;
                    },
                  ),
                ),
                if (costFields.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  attributes(costFields),
                ],
                const SizedBox(height: 16),
                CustomFieldInput(
                  field: const {
                    'key': rentalListingRoleKey,
                    'label': 'Listing role',
                    'type': 'select',
                    'required': true,
                    'options': rentalListingRoles,
                  },
                  value: _answers[rentalListingRoleKey],
                  showOptionsAsChips: true,
                  onChanged: (value) =>
                      setState(() => _answers[rentalListingRoleKey] = value),
                ),
              ],
            ]);
          }
          return Form(
            key: _form,
            child: ListView(
              padding: const EdgeInsets.all(18),
              children: [
                Text(
                  'A good listing starts\nwith the details.',
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Photos, honest descriptions and the right category help customers find you.',
                ),
                const SizedBox(height: 24),
                basics,
                const CommerceTitle('Photos & video'),
                ...photos,
                const CommerceTitle('Pricing & stock'),
                pricing,
                if (fields.isNotEmpty) ...[
                  const CommerceTitle('Category details'),
                  attributes(fields),
                ],
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 16),
                    child: Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: _busy
                      ? null
                      : () => _save(data['provider'] as Map, false),
                  child: Padding(
                    padding: const EdgeInsets.all(15),
                    child: Text(_busy ? 'Saving…' : 'Save listing'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _moveRentalStep(int step) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _rentalStep = step;
      _error = null;
    });
  }

  Widget _rentalWizard(Map provider, List<List<Widget>> steps) {
    final (title, description) = _rentalSteps[_rentalStep];
    final isLast = _rentalStep == steps.length - 1;
    return Form(
      key: _form,
      child: FormWizard(
        step: _rentalStep,
        totalSteps: steps.length,
        title: title,
        description: description,
        children: steps[_rentalStep],
        error: _error,
        busy: _busy || _locating || _uploadingPhoto,
        actionLabel: _busy
            ? 'Saving…'
            : isLast
            ? 'Save listing'
            : 'Next',
        onBack: _rentalStep == 0
            ? null
            : () => _moveRentalStep(_rentalStep - 1),
        onNext: () {
          if (isLast) {
            _save(provider, true);
            return;
          }
          if (!_form.currentState!.validate()) return;
          if (_rentalStep == 1 && _propertyLocation == null) {
            setState(
              () =>
                  _error = 'Detect and confirm the property’s location first.',
            );
            return;
          }
          if (_rentalStep == 2 && (_image?.isNotEmpty != true)) {
            setState(() => _error = 'Take a cover photo before continuing.');
            return;
          }
          _moveRentalStep(_rentalStep + 1);
        },
      ),
    );
  }

  String _rentalName() {
    final property = _answers['propertyType']?.toString().trim() ?? '';
    final area = _answers['neighbourhood']?.toString().trim() ?? '';
    final label = property.isEmpty ? 'Rental' : property;
    final title = area.isEmpty ? label : '$label in $area';
    return title.characters.take(200).toString();
  }

  List<Widget> _rentalPhotos() {
    final colors = Theme.of(context).colorScheme;
    return [
      Material(
        borderRadius: BorderRadius.circular(18),
        color: colors.surfaceContainerHigh,
        clipBehavior: Clip.antiAlias,
        child: AspectRatio(
          aspectRatio: 16 / 10,
          child: _image != null
              ? CommerceImage(_image)
              : Center(
                  child: Icon(
                    Icons.add_a_photo_outlined,
                    size: 40,
                    color: colors.onSurfaceVariant,
                  ),
                ),
        ),
      ),
      const SizedBox(height: 12),
      FilledButton.tonalIcon(
        onPressed: _uploadingPhoto
            ? null
            : () => _captureRentingPhoto(cover: true),
        icon: const Icon(Icons.camera_alt_outlined),
        label: Text(
          _uploadingPhoto
              ? 'Uploading…'
              : _image == null
              ? 'Take cover photo'
              : 'Retake cover photo',
        ),
      ),
      if (_image != null) ...[
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _uploadingPhoto || _gallery.length >= 40
              ? null
              : () => _captureRentingPhoto(cover: false),
          icon: const Icon(Icons.add_photo_alternate_outlined),
          label: const Text('Take another photo'),
        ),
      ],
      if (_gallery.isNotEmpty) ...[
        const SizedBox(height: 14),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (var i = 0; i < _gallery.length; i++)
              Stack(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: SizedBox.square(
                      dimension: 84,
                      child: isVideoUrl(_gallery[i])
                          ? ColoredBox(
                              color: colors.surfaceContainerHigh,
                              child: const Icon(Icons.videocam_outlined),
                            )
                          : CommerceImage(_gallery[i]),
                    ),
                  ),
                  PositionedDirectional(
                    top: 0,
                    end: 0,
                    child: IconButton.filledTonal(
                      tooltip: 'Remove photo ${i + 1}',
                      icon: const Icon(Icons.close, size: 16),
                      onPressed: _uploadingPhoto
                          ? null
                          : () => setState(() => _gallery.removeAt(i)),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ],
    ];
  }

  Future<void> _save(Map provider, bool isRenting) async {
    if (!_form.currentState!.validate()) return;
    if (isRenting && _propertyLocation == null) {
      setState(
        () => _error = 'Detect and confirm the property\'s location first.',
      );
      return;
    }
    final price = double.tryParse(_price.text) ?? 0,
        original = double.tryParse(_original.text),
        discount = int.tryParse(_discount.text),
        inventory = int.tryParse(_inventory.text);
    if (_kind == 'service' && _bookingMode != 'none' && price <= 0) {
      setState(
        () => _error = 'Bookable services need a price greater than zero.',
      );
      return;
    }
    if (_original.text.isNotEmpty && (original == null || original < price) ||
        _discount.text.isNotEmpty &&
            (discount == null ||
                discount < 1 ||
                discount > 100 ||
                original == null ||
                original <= 0) ||
        _inventory.text.isNotEmpty && (inventory == null || inventory < 0)) {
      setState(
        () => _error = 'Check the original price, discount and stock values.',
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    if (isRenting) {
      // One last anti-fraud check: confirming the location and filling in the rest of the form
      // can be minutes apart, so re-verify the provider is still there right before it goes live.
      try {
        final check = await checkRentingGeofence(
          _propertyLocation!.lat,
          _propertyLocation!.lng,
        );
        if (!mounted) return;
        if (!check.withinRange) {
          setState(() {
            _busy = false;
            _error =
                'You\'re about ${check.distanceMeters.round()} m from the confirmed location - '
                'submit from the property.';
          });
          return;
        }
      } catch (e) {
        if (!mounted) return;
        setState(() {
          _busy = false;
          _error = friendlyErrorMessage(e, fallback: 'We couldn’t save your listing.');
        });
        return;
      }
    }
    try {
      final payload = {
        'name': isRenting && widget.listingId == null
            ? _rentalName()
            : _name.text.trim(),
        'description': _description.text.trim(),
        'type': _kind,
        'price': price,
        'originalPrice': original,
        'discountPercent': discount,
        'inventory': inventory,
        'sku': _sku.text.trim().isEmpty ? null : _sku.text.trim(),
        'categoryId': provider['categoryId'],
        'productCategoryId': _kind == 'product' ? _category : null,
        'serviceCategoryId': _kind == 'service' ? _category : null,
        'shopCategoryId': _collection,
        'media': {'imageUrl': _image, 'gallery': _gallery},
        'customFields': _answers,
        'featured': _featured,
        'isNew': _isNew,
        'onlinePaymentEnabled': _online,
        'lat': _propertyLocation?.lat,
        'lng': _propertyLocation?.lng,
        'address': _propertyLocation?.address,
        if (_kind == 'service') ...{
          'bookingMode': isRenting ? 'none' : _bookingMode,
          'booking': isRenting || _bookingMode == 'none'
              ? <String, dynamic>{}
              : _booking,
        },
      };
      final api = ref.read(apiClientProvider);
      if (widget.listingId == null) {
        await api.post('/listings', body: payload);
      } else {
        await api.patch('/listings/${widget.listingId}', body: payload);
      }
      if (!mounted) return;
      ref.invalidate(workspaceDataProvider('/listings/me?limit=100'));
      ref.invalidate(
        workspaceDataProvider('/listings/me?type=product&limit=100'),
      );
      if (isRenting) ref.invalidate(providerRentalsProvider);
      ref.invalidate(listingFormDataProvider(widget.listingId));
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted)
        setState(() {
          _busy = false;
          _error = friendlyErrorMessage(e, fallback: 'We couldn’t save your listing.');
        });
    }
  }
}
