import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;

import '../../../core/utils/money.dart';
import '../../nearby/presentation/nearby_map.dart' show googleMapsConfiguredProvider;
import '../../ride/data/device_location_service.dart';
import '../../shop/domain/product.dart';
import '../../shop/presentation/widgets/product_card.dart';
import '../application/renting_providers.dart';
import 'renting_home_screen.dart' show openRentingFilterSheet;

const _kampala = gm.LatLng(0.3476, 32.5825);

/// The Renting module's home - modelled on NyumbaUg's own map-first mobile home
/// (nyumbaug.com): a full-screen map of nearby houses with a draggable bottom
/// sheet of cards, rather than the list-first MVP this module shipped with
/// first (`RentingHomeScreen`, kept as the "List" view one tap away).
class RentingMapScreen extends ConsumerStatefulWidget {
  const RentingMapScreen({super.key});
  @override
  ConsumerState<RentingMapScreen> createState() => _RentingMapScreenState();
}

class _RentingMapScreenState extends ConsumerState<RentingMapScreen> {
  gm.GoogleMapController? _map;
  final _sheet = DraggableScrollableController();
  final _query = TextEditingController();
  String? _activeId;
  gm.MapType _mapType = gm.MapType.normal;
  bool _sheetExpanded = true;
  bool _locating = false;

  static const _collapsedSize = 0.14, _initialSize = 0.34, _expandedSize = 0.72;

  @override
  void initState() {
    super.initState();
    _sheet.addListener(() {
      final expanded = _sheet.size > (_collapsedSize + _initialSize) / 2;
      if (expanded != _sheetExpanded) setState(() => _sheetExpanded = expanded);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _nearMe(recenterOnly: true));
  }

  @override
  void dispose() {
    _sheet.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _nearMe({bool recenterOnly = false}) async {
    setState(() => _locating = true);
    try {
      final location = await const DeviceLocationService().currentLocation();
      if (!mounted) return;
      await _map?.animateCamera(
        gm.CameraUpdate.newLatLngZoom(gm.LatLng(location.lat, location.lng), 14),
      );
      if (!recenterOnly) {
        ref.read(rentingSearchProvider.notifier).nearMe(location.lat, location.lng);
      } else {
        ref.read(rentingSearchProvider.notifier).applyFilters(
          (f) => f.copyWith(lat: location.lat, lng: location.lng, radiusKm: 15, sort: 'nearest'),
        );
      }
    } catch (_) {
      // Keep the default Kampala-centred view when location isn't available.
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _focusOn(Product item) {
    setState(() => _activeId = item.id);
    if (item.lat != null && item.lng != null) {
      _map?.animateCamera(gm.CameraUpdate.newLatLng(gm.LatLng(item.lat!, item.lng!)));
    }
    if (_sheet.size < _initialSize) {
      _sheet.animateTo(_initialSize, duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(rentingSearchProvider);
    final notifier = ref.read(rentingSearchProvider.notifier);
    final c = Theme.of(context).colorScheme;
    final available = ref.watch(googleMapsConfiguredProvider).valueOrNull == true;
    final pinned = state.items.where((i) => i.lat != null && i.lng != null).toList();
    final active = pinned.where((i) => i.id == _activeId).firstOrNull ?? pinned.firstOrNull;

    final markers = <gm.Marker>{
      for (final item in pinned)
        gm.Marker(
          markerId: gm.MarkerId(item.id),
          position: gm.LatLng(item.lat!, item.lng!),
          icon: gm.BitmapDescriptor.defaultMarkerWithHue(
            item.id == active?.id ? gm.BitmapDescriptor.hueAzure : gm.BitmapDescriptor.hueRed,
          ),
          zIndexInt: item.id == active?.id ? 2 : 1,
          onTap: () => _focusOn(item),
        ),
    };

    return Scaffold(
      body: Stack(
        children: [
          Positioned.fill(
            child: available
                ? gm.GoogleMap(
                    initialCameraPosition: const gm.CameraPosition(target: _kampala, zoom: 13),
                    mapType: _mapType,
                    markers: markers,
                    onMapCreated: (map) => _map = map,
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                    mapToolbarEnabled: false,
                    compassEnabled: false,
                    onTap: (_) {
                      if (_sheet.size > _collapsedSize + 0.02) {
                        _sheet.animateTo(_collapsedSize, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
                      }
                    },
                  )
                : ColoredBox(
                    color: c.surfaceContainerHigh,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.map_outlined, color: c.primary, size: 36),
                            const SizedBox(height: 10),
                            const Text('Map unavailable right now - browse the list instead.'),
                          ],
                        ),
                      ),
                    ),
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      _RoundIconButton(
                        icon: Icons.arrow_back_rounded,
                        onTap: () => context.canPop() ? context.pop() : context.go('/services'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Material(
                          color: Colors.white,
                          elevation: 3,
                          borderRadius: BorderRadius.circular(999),
                          child: TextField(
                            controller: _query,
                            textInputAction: TextInputAction.search,
                            decoration: const InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: EdgeInsets.symmetric(horizontal: 18, vertical: 14),
                              prefixIcon: Icon(Icons.search, size: 20),
                              hintText: 'Search Ntinda, Kisaasi...',
                            ),
                            onSubmitted: notifier.search,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _RoundIconButton(
                        icon: Icons.tune,
                        badge: state.filters.activeCount,
                        onTap: () => openRentingFilterSheet(context, notifier, state.filters),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        for (final (label, type) in const [
                          ('All', null),
                          ('Bedsitters', 'Bedsitter'),
                          ('Single Rooms', 'Single Room'),
                          ('Apartments', 'Apartment'),
                          ('Houses', 'House'),
                        ])
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(label),
                              selected: state.filters.propertyType == type,
                              backgroundColor: Colors.white,
                              onSelected: (_) => notifier.applyFilters(
                                (f) => f.copyWith(propertyType: type, clearPropertyType: type == null),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            right: 14,
            bottom: MediaQuery.of(context).size.height * _collapsedSize + 20,
            child: Column(
              children: [
                _RoundIconButton(
                  icon: _mapType == gm.MapType.normal ? Icons.map_outlined : Icons.satellite_alt_outlined,
                  onTap: () => setState(
                    () => _mapType = _mapType == gm.MapType.normal ? gm.MapType.satellite : gm.MapType.normal,
                  ),
                ),
                const SizedBox(height: 10),
                _RoundIconButton(
                  icon: Icons.my_location,
                  busy: _locating,
                  onTap: () => _nearMe(),
                ),
              ],
            ),
          ),
          DraggableScrollableSheet(
            controller: _sheet,
            initialChildSize: _initialSize,
            minChildSize: _collapsedSize,
            maxChildSize: _expandedSize,
            snap: true,
            snapSizes: const [_collapsedSize, _initialSize, _expandedSize],
            builder: (context, scrollController) => Material(
              color: Colors.white,
              elevation: 12,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              child: Column(
                children: [
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _sheet.animateTo(
                      _sheetExpanded ? _collapsedSize : _initialSize,
                      duration: const Duration(milliseconds: 200),
                      curve: Curves.easeOut,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Center(
                        child: Container(
                          width: 44,
                          height: 5,
                          decoration: BoxDecoration(
                            color: c.outlineVariant,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: SingleChildScrollView(
                      controller: scrollController,
                      physics: const ClampingScrollPhysics(),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                        child: _sheetExpanded
                            ? _ExpandedSheetContent(state: state, active: active)
                            : _CollapsedSheetSummary(active: active, total: state.total),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ExpandedSheetContent extends StatelessWidget {
  const _ExpandedSheetContent({required this.state, required this.active});
  final RentingSearchState state;
  final Product? active;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${state.total} NEARBY RENTALS'.toUpperCase(),
                    style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c.primary, letterSpacing: .5),
                  ),
                  const Text('Browse rentals', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800)),
                ],
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => context.push('/services/renting/list'),
              icon: const Icon(Icons.view_list_outlined, size: 18),
              label: const Text('List'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (state.loading && state.items.isEmpty)
          const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
        else if (state.items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('No homes found in this area yet.'),
          )
        else
          SizedBox(
            height: 265,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final item in state.items)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: SizedBox(
                      width: 210,
                      child: ProductCard(
                        product: item,
                        onTap: (nav) => context.push('/shop/product/${nav.product.id}', extra: nav),
                      ),
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _CollapsedSheetSummary extends StatelessWidget {
  const _CollapsedSheetSummary({required this.active, required this.total});
  final Product? active;
  final int total;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                active != null ? formatUgx(active!.price) : 'Browse rentals',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
              Text(
                active?.district ?? '$total nearby · tap to open',
                style: TextStyle(fontSize: 12, color: c.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Icon(Icons.keyboard_arrow_up_rounded, color: c.onSurfaceVariant),
      ],
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({required this.icon, required this.onTap, this.busy = false, this.badge = 0});
  final IconData icon;
  final VoidCallback onTap;
  final bool busy;
  final int badge;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: const CircleBorder(),
    elevation: 3,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Badge(
          isLabelVisible: badge > 0,
          label: Text('$badge'),
          child: Center(
            child: busy
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                : Icon(icon, size: 20, color: Colors.black87),
          ),
        ),
      ),
    ),
  );
}
