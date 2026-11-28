import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../ride/data/device_location_service.dart';
import '../../shop/presentation/commerce_widgets.dart';
import '../../shop/presentation/product_layout.dart';
import '../application/renting_providers.dart';

const _propertyTypes = ['Apartment', 'House', 'Bedsitter', 'Single Room', 'Rooms'];
const _amenityOptions = [
  'Water supply', 'Private bathroom', 'Kitchen', 'Parking', 'Security',
  'Gated compound', 'Prepaid electricity', 'Balcony', 'Internet ready', 'Pets allowed',
];

/// The Renting module's home: a house-rental finder modelled on NyumbaUg's
/// list+filters browse view, built on Gabla's own listing/provider system
/// (see ListingService#searchRentals). The interactive map view NyumbaUg
/// also offers is deliberately deferred - this ships the list-first MVP.
class RentingHomeScreen extends ConsumerStatefulWidget {
  const RentingHomeScreen({super.key});
  @override
  ConsumerState<RentingHomeScreen> createState() => _RentingHomeScreenState();
}

class _RentingHomeScreenState extends ConsumerState<RentingHomeScreen> {
  final _query = TextEditingController();
  bool _locating = false;

  Future<void> _nearMe() async {
    setState(() => _locating = true);
    try {
      final location = await const DeviceLocationService().currentLocation();
      ref.read(rentingSearchProvider.notifier).nearMe(location.lat, location.lng);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _listProperty() async {
    // A signed-out visitor (or one not yet a provider) can't read the provider-only category
    // picker - let the router's own sign-in redirect handle them instead of throwing here.
    String? categoryId;
    try {
      categoryId = await ref.read(rentingCategoryIdProvider.future);
    } catch (_) {
      categoryId = null;
    }
    if (mounted) {
      context.push(
        '/profile/listings/new?type=service${categoryId != null ? '&categoryId=$categoryId' : ''}',
      );
    }
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(rentingSearchProvider);
    final notifier = ref.read(rentingSearchProvider.notifier);
    final f = state.filters;
    return Scaffold(
      appBar: CommerceAppBar(
        title: 'Renting',
        actions: [
          IconButton(
            tooltip: 'Map view',
            onPressed: () => context.push('/services/renting'),
            icon: const Icon(Icons.map_outlined),
          ),
          IconButton(
            tooltip: 'List your property',
            onPressed: _listProperty,
            icon: const Icon(Icons.add_home_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async => notifier.retry(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Text(
              'Find your next home.',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Explore the neighbourhood, contact the provider, make it yours.',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _query,
                    textInputAction: TextInputAction.search,
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Try Ntinda, Kisaasi or Entebbe',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: notifier.search,
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Near me',
                  onPressed: _locating ? null : _nearMe,
                  icon: _locating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location),
                ),
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  tooltip: 'Filters',
                  onPressed: () => _openFilters(context, notifier, f),
                  icon: Badge(
                    isLabelVisible: f.activeCount > 0,
                    label: Text('${f.activeCount}'),
                    child: const Icon(Icons.tune),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.loading && state.items.isEmpty
                        ? 'Finding homes…'
                        : '${state.total} ${state.total == 1 ? 'home' : 'homes'}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                DropdownButton<String>(
                  value: f.sort,
                  underline: const SizedBox(),
                  items: [
                    const DropdownMenuItem(value: 'newest', child: Text('Newest first')),
                    const DropdownMenuItem(value: 'price_asc', child: Text('Rent: low to high')),
                    const DropdownMenuItem(value: 'price_desc', child: Text('Rent: high to low')),
                    if (f.lat != null)
                      const DropdownMenuItem(value: 'nearest', child: Text('Nearest first')),
                  ],
                  onChanged: (v) => v == null
                      ? null
                      : notifier.applyFilters((x) => x.copyWith(sort: v)),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (state.error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: CommerceEmpty(
                  title: 'Could not load homes',
                  message: state.error!,
                  action: 'Try again',
                  onAction: notifier.retry,
                  icon: Icons.wifi_off,
                ),
              )
            else if (state.loading && state.items.isEmpty)
              const CommerceLoading()
            else if (state.items.isEmpty)
              CommerceEmpty(
                title: 'No homes match this search',
                message: 'Try a nearby neighbourhood, a higher budget or fewer filters.',
                action: 'Clear search',
                onAction: () {
                  _query.clear();
                  notifier.applyFilters(
                    (x) => const RentingFilters(),
                  );
                },
                icon: Icons.home_work_outlined,
              )
            else ...[
              ProductLayout(items: state.items, listView: true),
              if (state.hasMore)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Center(
                    child: OutlinedButton(
                      onPressed: state.loading ? null : notifier.loadMore,
                      child: Text(state.loading ? 'Loading…' : 'Show more homes'),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 24),
            Center(
              child: TextButton.icon(
                onPressed: _listProperty,
                icon: const Icon(Icons.add_home_outlined),
                label: const Text('List your property on Renting'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openFilters(
    BuildContext context,
    RentingSearchController notifier,
    RentingFilters current,
  ) => openRentingFilterSheet(context, notifier, current);
}

/// Shared between the map home and the list view - both filter the same
/// underlying `rentingSearchProvider` state.
void openRentingFilterSheet(
  BuildContext context,
  RentingSearchController notifier,
  RentingFilters current,
) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => RentingFilterSheet(initial: current, onApply: notifier.applyFilters),
  );
}

class RentingFilterSheet extends StatefulWidget {
  const RentingFilterSheet({super.key, required this.initial, required this.onApply});
  final RentingFilters initial;
  final void Function(RentingFilters Function(RentingFilters)) onApply;
  @override
  State<RentingFilterSheet> createState() => _RentingFilterSheetState();
}

class _RentingFilterSheetState extends State<RentingFilterSheet> {
  late String? _propertyType = widget.initial.propertyType;
  late bool? _furnished = widget.initial.furnished;
  late int? _minBedrooms = widget.initial.minBedrooms;
  late List<String> _amenities = List.of(widget.initial.amenities);
  late final _minPrice = TextEditingController(
    text: widget.initial.minPrice?.toStringAsFixed(0) ?? '',
  );
  late final _maxPrice = TextEditingController(
    text: widget.initial.maxPrice?.toStringAsFixed(0) ?? '',
  );

  @override
  void dispose() {
    _minPrice.dispose();
    _maxPrice.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        4,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Find the right fit',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 4),
            const Text('All prices are monthly rent in Uganda shillings.'),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _minPrice,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Minimum rent'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _maxPrice,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Maximum rent'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: _propertyType,
              decoration: const InputDecoration(labelText: 'Property type'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Any type')),
                for (final t in _propertyTypes)
                  DropdownMenuItem(value: t, child: Text(t)),
              ],
              onChanged: (v) => setState(() => _propertyType = v),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<int>(
              initialValue: _minBedrooms,
              decoration: const InputDecoration(labelText: 'Bedrooms'),
              items: [
                const DropdownMenuItem(value: null, child: Text('Any')),
                for (final n in [1, 2, 3, 4])
                  DropdownMenuItem(value: n, child: Text('$n+ bedrooms')),
              ],
              onChanged: (v) => setState(() => _minBedrooms = v),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<bool>(
              initialValue: _furnished,
              decoration: const InputDecoration(labelText: 'Furnishing'),
              items: const [
                DropdownMenuItem(value: null, child: Text('Any')),
                DropdownMenuItem(value: true, child: Text('Furnished')),
                DropdownMenuItem(value: false, child: Text('Unfurnished')),
              ],
              onChanged: (v) => setState(() => _furnished = v),
            ),
            const SizedBox(height: 14),
            const Text('Amenities', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in _amenityOptions)
                  FilterChip(
                    label: Text(a),
                    selected: _amenities.contains(a),
                    onSelected: (sel) => setState(
                      () => sel ? _amenities.add(a) : _amenities.remove(a),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                TextButton(
                  onPressed: () => setState(() {
                    _propertyType = null;
                    _furnished = null;
                    _minBedrooms = null;
                    _amenities = [];
                    _minPrice.clear();
                    _maxPrice.clear();
                  }),
                  child: const Text('Reset'),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: () {
                    widget.onApply(
                      (f) => f.copyWith(
                        propertyType: _propertyType,
                        clearPropertyType: _propertyType == null,
                        furnished: _furnished,
                        clearFurnished: _furnished == null,
                        minBedrooms: _minBedrooms,
                        clearMinBedrooms: _minBedrooms == null,
                        amenities: _amenities,
                        minPrice: double.tryParse(_minPrice.text),
                        clearMinPrice: _minPrice.text.trim().isEmpty,
                        maxPrice: double.tryParse(_maxPrice.text),
                        clearMaxPrice: _maxPrice.text.trim().isEmpty,
                      ),
                    );
                    Navigator.pop(context);
                  },
                  child: const Text('Show homes'),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}
