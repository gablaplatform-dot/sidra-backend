import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/font_group.dart';
import '../../ride/data/device_location_service.dart';
import '../../shop/presentation/commerce_widgets.dart' show CommerceEmpty, CommerceLoading;
import '../application/renting_providers.dart';
import 'renting_design.dart';
import 'widgets/property_card.dart';

const _propertyTypes = ['Apartment', 'House', 'Bedsitter', 'Single Room', 'Rooms'];
const _amenityOptions = [
  'Water supply', 'Private bathroom', 'Kitchen', 'Parking', 'Security',
  'Gated compound', 'Prepaid electricity', 'Balcony', 'Internet ready', 'Pets allowed',
];

/// The Renting module's "List" view: the same search/filter state as the map
/// home, read as a scrollable list instead - see ListingService#searchRentals.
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
      backgroundColor: RentingColors.cream,
      appBar: AppBar(
        backgroundColor: RentingColors.cream,
        surfaceTintColor: RentingColors.cream,
        title: const Text('Renting'),
        actions: [
          IconButton(
            tooltip: 'Map view',
            onPressed: () => context.push('/services/renting'),
            icon: const Icon(Icons.map_outlined, color: RentingColors.ink),
          ),
          IconButton(
            tooltip: 'List your property',
            onPressed: _listProperty,
            icon: const Icon(Icons.add_home_outlined, color: RentingColors.ink),
          ),
        ],
      ),
      body: RefreshIndicator(
        color: RentingColors.accent,
        onRefresh: () async => notifier.retry(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            Text('Find your next home.', style: AppTypography.of(context).display(size: 26)),
            const SizedBox(height: 4),
            Text(
              'Explore the neighbourhood, contact the provider, make it yours.',
              style: TextStyle(color: Colors.grey.shade600),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Material(
                    color: Colors.white,
                    elevation: 2,
                    shadowColor: Colors.black12,
                    borderRadius: BorderRadius.circular(16),
                    child: TextField(
                      controller: _query,
                      textInputAction: TextInputAction.search,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search, color: RentingColors.accent),
                        hintText: 'Try Ntinda, Kisaasi or Entebbe',
                        border: InputBorder.none,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(vertical: 14),
                      ),
                      onSubmitted: notifier.search,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _SquareIconButton(
                  tooltip: 'Near me',
                  onPressed: _locating ? null : _nearMe,
                  child: _locating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: RentingColors.accent),
                        )
                      : const Icon(Icons.my_location, color: RentingColors.ink),
                ),
                const SizedBox(width: 6),
                _SquareIconButton(
                  tooltip: 'Filters',
                  onPressed: () => openRentingFilterSheet(context, notifier, f),
                  child: Badge(
                    isLabelVisible: f.activeCount > 0,
                    backgroundColor: RentingColors.accent,
                    label: Text('${f.activeCount}'),
                    child: const Icon(Icons.tune, color: RentingColors.ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: Text(
                    state.loading && state.items.isEmpty
                        ? 'Finding homes…'
                        : '${state.total} ${state.total == 1 ? 'home' : 'homes'}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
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
              for (final item in state.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: PropertyCard(property: item, listView: true),
                ),
              if (state.hasMore)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 8),
                  child: Center(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: RentingColors.ink,
                        side: const BorderSide(color: RentingColors.ink),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                      ),
                      onPressed: state.loading ? null : notifier.loadMore,
                      child: Text(state.loading ? 'Loading…' : 'Show more homes'),
                    ),
                  ),
                ),
            ],
            const SizedBox(height: 10),
            Center(
              child: TextButton.icon(
                onPressed: _listProperty,
                style: TextButton.styleFrom(foregroundColor: RentingColors.accentDark),
                icon: const Icon(Icons.add_home_outlined),
                label: const Text('List your property on Renting'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SquareIconButton extends StatelessWidget {
  const _SquareIconButton({required this.child, required this.onPressed, required this.tooltip});
  final Widget child;
  final VoidCallback? onPressed;
  final String tooltip;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    elevation: 2,
    shadowColor: Colors.black12,
    borderRadius: BorderRadius.circular(16),
    child: InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: onPressed,
      child: Tooltip(
        message: tooltip,
        child: SizedBox(width: 48, height: 48, child: Center(child: child)),
      ),
    ),
  );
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
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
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

  Widget _sectionLabel(String text) =>
      Text(text, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13));

  Widget _pillChoice<T>({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => Material(
    color: selected ? RentingColors.accent : Colors.grey.shade100,
    borderRadius: BorderRadius.circular(999),
    child: InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        child: Text(
          label,
          style: TextStyle(
            fontWeight: FontWeight.w700,
            fontSize: 12.5,
            color: selected ? Colors.white : RentingColors.ink,
          ),
        ),
      ),
    ),
  );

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
            Text('Find the right fit', style: AppTypography.of(context).display(size: 22)),
            const SizedBox(height: 4),
            Text(
              'All prices are monthly rent in Uganda shillings.',
              style: TextStyle(color: Colors.grey.shade600),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _minPrice,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Minimum rent',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _maxPrice,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Maximum rent',
                      filled: true,
                      fillColor: Colors.grey.shade100,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _sectionLabel('Property type'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _pillChoice(
                  label: 'Any',
                  selected: _propertyType == null,
                  onTap: () => setState(() => _propertyType = null),
                ),
                for (final t in _propertyTypes)
                  _pillChoice(
                    label: t,
                    selected: _propertyType == t,
                    onTap: () => setState(() => _propertyType = t),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _sectionLabel('Bedrooms'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _pillChoice(
                  label: 'Any',
                  selected: _minBedrooms == null,
                  onTap: () => setState(() => _minBedrooms = null),
                ),
                for (final n in [1, 2, 3, 4])
                  _pillChoice(
                    label: '$n+',
                    selected: _minBedrooms == n,
                    onTap: () => setState(() => _minBedrooms = n),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            _sectionLabel('Furnishing'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _pillChoice(
                  label: 'Any',
                  selected: _furnished == null,
                  onTap: () => setState(() => _furnished = null),
                ),
                _pillChoice(
                  label: 'Furnished',
                  selected: _furnished == true,
                  onTap: () => setState(() => _furnished = true),
                ),
                _pillChoice(
                  label: 'Unfurnished',
                  selected: _furnished == false,
                  onTap: () => setState(() => _furnished = false),
                ),
              ],
            ),
            const SizedBox(height: 18),
            _sectionLabel('Amenities'),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final a in _amenityOptions)
                  _pillChoice(
                    label: a,
                    selected: _amenities.contains(a),
                    onTap: () => setState(
                      () => _amenities.contains(a) ? _amenities.remove(a) : _amenities.add(a),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 24),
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
                  style: TextButton.styleFrom(foregroundColor: RentingColors.ink),
                  child: const Text('Reset'),
                ),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: RentingColors.accent,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  ),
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
