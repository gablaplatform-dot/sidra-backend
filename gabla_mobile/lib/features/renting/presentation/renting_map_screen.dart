import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;

import '../../../core/theme/font_group.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../nearby/presentation/nearby_map.dart'
    show googleMapsConfiguredProvider;
import '../../coins/coin_wallet.dart';
import '../../ride/data/device_location_service.dart';
import '../../shop/domain/product.dart';
import '../application/renting_providers.dart';
import 'renting_design.dart';
import 'renting_home_screen.dart' show openRentingFilterSheet;
import 'widgets/property_card.dart';

const _kampala = gm.LatLng(0.3476, 32.5825);
const _initialZoom = 13.0;

enum _PinSize { dot, compact, full }

typedef _PinStyle = (String, bool, _PinSize);

const _categories = [
  ('All', null, Icons.apps_rounded),
  ('Bedsitters', 'Bedsitter', Icons.bed_outlined),
  ('Single Rooms', 'Single Room', Icons.door_front_door_outlined),
  ('Apartments', 'Apartment', Icons.apartment_outlined),
  ('Houses', 'House', Icons.house_outlined),
];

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
  final _cards = ScrollController();
  final _query = TextEditingController();
  String? _activeId;
  gm.MapType _mapType = gm.MapType.normal;
  bool _sheetExpanded = true;
  bool _locating = false;
  double _cameraZoom = _initialZoom;
  _PinSize _pinSize = _PinSize.compact;
  final _pins = <_PinStyle, gm.BitmapDescriptor>{};
  final _pendingPins = <_PinStyle>{};

  static const _collapsedSize = 0.16, _initialSize = 0.38, _expandedSize = 0.75;

  @override
  void initState() {
    super.initState();
    _sheet.addListener(() {
      final expanded = _sheet.size > (_collapsedSize + _initialSize) / 2;
      if (expanded != _sheetExpanded) setState(() => _sheetExpanded = expanded);
    });
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _nearMe(recenterOnly: true),
    );
  }

  @override
  void dispose() {
    _sheet.dispose();
    _cards.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _nearMe({bool recenterOnly = false}) async {
    setState(() => _locating = true);
    try {
      final location = await const DeviceLocationService().currentLocation();
      if (!mounted) return;
      await _map?.animateCamera(
        gm.CameraUpdate.newLatLngZoom(
          gm.LatLng(location.lat, location.lng),
          14,
        ),
      );
      if (!recenterOnly) {
        ref
            .read(rentingSearchProvider.notifier)
            .nearMe(location.lat, location.lng);
      } else {
        ref
            .read(rentingSearchProvider.notifier)
            .applyFilters(
              (f) => f.copyWith(
                lat: location.lat,
                lng: location.lng,
                radiusKm: 15,
                sort: 'nearest',
              ),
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
    if (_cards.hasClients) _cards.jumpTo(0);
    if (item.lat != null && item.lng != null) {
      _map?.animateCamera(
        gm.CameraUpdate.newLatLng(gm.LatLng(item.lat!, item.lng!)),
      );
    }
    if (_sheet.size < _initialSize) {
      _sheet.animateTo(
        _initialSize,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  }

  void _updatePinSize() {
    final size = switch (_cameraZoom) {
      < 12.5 => _PinSize.dot,
      < 15 => _PinSize.compact,
      _ => _PinSize.full,
    };
    if (size != _pinSize) setState(() => _pinSize = size);
  }

  _PinStyle _pinStyle(Product item, bool selected) {
    final price = shortUgx(item.price);
    final label = switch (_pinSize) {
      _PinSize.dot => '',
      _PinSize.compact => price.substring(4),
      _PinSize.full => price,
    };
    return (label, selected, _pinSize);
  }

  void _preparePins(Iterable<_PinStyle> styles) {
    final missing = styles
        .where((style) => !_pins.containsKey(style) && _pendingPins.add(style))
        .toList();
    if (missing.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final icons = await Future.wait(missing.map(_drawPin));
      if (!mounted) return;
      setState(() {
        _pendingPins.removeAll(missing);
        _pins.addAll(Map.fromIterables(missing, icons));
      });
    });
  }

  Future<gm.BitmapDescriptor> _drawPin(_PinStyle style) async {
    final (label, selected, size) = style;
    const pixelRatio = 2.5;
    final hasLabel = size != _PinSize.dot;
    final full = size == _PinSize.full;
    final paint = Paint()
      ..color = selected ? RentingColors.ink : RentingColors.accent;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    final double width;
    final double height;
    if (!hasLabel) {
      width = selected ? 16 : 12;
      height = width;
      final center = Offset(width / 2, height / 2);
      canvas.drawCircle(center, width / 2, Paint()..color = Colors.white);
      canvas.drawCircle(center, width / 2 - 1.5, paint);
    } else {
      final text = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: selected ? Colors.white : RentingColors.ink,
            fontSize: full ? 12 : 10,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final paddingH = full ? 8.0 : 5.0;
      final paddingV = full ? 4.0 : 3.0;
      final bodyHeight = text.height + paddingV * 2;
      final tail = full ? 4.0 : 3.0;
      width = text.width + paddingH * 2;
      height = bodyHeight + tail;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, 0, width, bodyHeight),
          Radius.circular(bodyHeight / 2),
        ),
        paint,
      );
      canvas.drawPath(
        ui.Path()
          ..moveTo(width / 2 - tail, bodyHeight - 1)
          ..lineTo(width / 2, height)
          ..lineTo(width / 2 + tail, bodyHeight - 1)
          ..close(),
        paint,
      );
      text.paint(canvas, Offset(paddingH, paddingV));
      text.dispose();
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (width * pixelRatio).ceil(),
      (height * pixelRatio).ceil(),
    );
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    if (bytes == null) return gm.BitmapDescriptor.defaultMarker;
    return gm.BitmapDescriptor.bytes(
      bytes.buffer.asUint8List(),
      imagePixelRatio: pixelRatio,
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(rentingSearchProvider);
    final notifier = ref.read(rentingSearchProvider.notifier);
    final available =
        ref.watch(googleMapsConfiguredProvider).valueOrNull == true;
    final pinned = state.items
        .where((i) => i.lat != null && i.lng != null)
        .toList();
    final active =
        pinned.where((i) => i.id == _activeId).firstOrNull ??
        pinned.firstOrNull;
    final styles = {
      for (final item in pinned)
        item.id: _pinStyle(item, item.id == active?.id),
    };
    if (available) _preparePins(styles.values);

    final markers = <gm.Marker>{
      for (final item in pinned)
        if (_pins[styles[item.id]] case final icon?)
          gm.Marker(
            markerId: gm.MarkerId(item.id),
            position: gm.LatLng(item.lat!, item.lng!),
            anchor: _pinSize == _PinSize.dot
                ? const Offset(.5, .5)
                : const Offset(.5, 1),
            icon: icon,
            zIndexInt: item.id == active?.id ? 2 : 1,
            consumeTapEvents: true,
            onTap: () => _focusOn(item),
          ),
    };
    final colors = Theme.of(context).colorScheme;
    final sheetColor = Color.alphaBlend(
      colors.primary.withValues(alpha: .07),
      colors.surface,
    );
    final searchFill = Color.alphaBlend(
      colors.onSurface.withValues(alpha: .07),
      colors.surface,
    );
    final searchBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(10),
      borderSide: BorderSide.none,
    );

    return Scaffold(
      backgroundColor: RentingColors.cream,
      body: Stack(
        children: [
          Positioned.fill(
            child: available
                ? gm.GoogleMap(
                    initialCameraPosition: const gm.CameraPosition(
                      target: _kampala,
                      zoom: _initialZoom,
                    ),
                    mapType: _mapType,
                    markers: markers,
                    onMapCreated: (map) => _map = map,
                    onCameraMove: (position) => _cameraZoom = position.zoom,
                    onCameraIdle: _updatePinSize,
                    myLocationButtonEnabled: false,
                    zoomControlsEnabled: false,
                    mapToolbarEnabled: false,
                    compassEnabled: false,
                    onTap: (_) {
                      if (_sheet.size > _collapsedSize + 0.02) {
                        _sheet.animateTo(
                          _collapsedSize,
                          duration: const Duration(milliseconds: 200),
                          curve: Curves.easeOut,
                        );
                      }
                    },
                  )
                : Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.map_outlined,
                            color: RentingColors.accent,
                            size: 36,
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Map unavailable right now - browse the list instead.',
                          ),
                        ],
                      ),
                    ),
                  ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Material(
                  color: colors.surface,
                  elevation: 2,
                  shadowColor: Colors.black26,
                  child: SafeArea(
                    bottom: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Back',
                            icon: const Icon(Icons.arrow_back_rounded),
                            color: colors.onSurface,
                            onPressed: () => context.canPop()
                                ? context.pop()
                                : context.go('/services'),
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: TextField(
                              controller: _query,
                              textInputAction: TextInputAction.search,
                              style: TextStyle(color: colors.onSurface),
                              decoration: InputDecoration(
                                isDense: true,
                                filled: true,
                                fillColor: searchFill,
                                border: searchBorder,
                                enabledBorder: searchBorder,
                                focusedBorder: searchBorder.copyWith(
                                  borderSide: BorderSide(color: colors.primary),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 12,
                                ),
                                prefixIcon: Icon(
                                  Icons.search,
                                  size: 20,
                                  color: colors.onSurfaceVariant,
                                ),
                                hintStyle: TextStyle(
                                  color: colors.onSurfaceVariant,
                                ),
                                hintText: 'Search rentals',
                              ),
                              onSubmitted: notifier.search,
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: 'Filters',
                            color: colors.onSurface,
                            icon: Badge(
                              isLabelVisible: state.filters.activeCount > 0,
                              label: Text('${state.filters.activeCount}'),
                              child: const Icon(Icons.tune),
                            ),
                            onPressed: () => openRentingFilterSheet(
                              context,
                              notifier,
                              state.filters,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 38,
                  child: ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final (label, type, icon) in _categories)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: _CategoryChip(
                            label: label,
                            icon: icon,
                            selected: state.filters.propertyType == type,
                            onTap: () => notifier.applyFilters(
                              (f) => f.copyWith(
                                propertyType: type,
                                clearPropertyType: type == null,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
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
                  icon: Icons.my_location_rounded,
                  accent: true,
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
              color: sheetColor,
              surfaceTintColor: Colors.transparent,
              elevation: 16,
              shadowColor: Colors.black38,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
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
                            color: colors.outlineVariant,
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
                            ? _ExpandedSheetContent(
                                state: state,
                                selectedId: _activeId,
                                cards: _cards,
                              )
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

class _CategoryChip extends StatelessWidget {
  const _CategoryChip({required this.label, required this.icon, required this.selected, required this.onTap});
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: selected ? RentingColors.accent : Colors.white,
    borderRadius: BorderRadius.circular(999),
    elevation: selected ? 3 : 1,
    shadowColor: Colors.black26,
    child: InkWell(
      borderRadius: BorderRadius.circular(999),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: selected ? Colors.white : RentingColors.ink),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: selected ? Colors.white : RentingColors.ink,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ExpandedSheetContent extends StatelessWidget {
  const _ExpandedSheetContent({
    required this.state,
    required this.selectedId,
    required this.cards,
  });
  final RentingSearchState state;
  final String? selectedId;
  final ScrollController cards;
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final selected = state.items.where((item) => item.id == selectedId).firstOrNull;
    final ordered = [
      ?selected,
      ...state.items.where((item) => item.id != selected?.id),
    ];
    final heading = AppTypography.of(context)
        .display(size: 20)
        .copyWith(color: colors.onSurface);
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
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      color: colors.onSurfaceVariant,
                      letterSpacing: .6,
                    ),
                  ),
                  Text('Browse rentals', style: heading),
                ],
              ),
            ),
            const CoinBalance(),
            const SizedBox(width: 4),
            Material(
              color: RentingColors.ink,
              borderRadius: BorderRadius.circular(999),
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () => context.push('/services/renting/list'),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.view_list_outlined, size: 16, color: Colors.white),
                      SizedBox(width: 6),
                      Text(
                        'List',
                        style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 14),
        if (state.loading && state.items.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: PageLoadingPlaceholder(rows: 2),
          )
        else if (state.items.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('No homes found in this area yet.'),
          )
        else
          SizedBox(
            height: 270,
            child: ListView(
              controller: cards,
              scrollDirection: Axis.horizontal,
              children: [
                for (final item in ordered)
                  Padding(
                    key: ValueKey(item.id),
                    padding: const EdgeInsets.only(right: 12),
                    child: SizedBox(width: 200, child: PropertyCard(property: item)),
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
    final colors = Theme.of(context).colorScheme;
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                active != null ? shortUgx(active!.price) : 'Browse rentals',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: colors.onSurface,
                ),
              ),
              Text(
                active?.district ?? '$total nearby · tap to open',
                style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
              ),
            ],
          ),
        ),
        Icon(Icons.keyboard_arrow_up_rounded, color: colors.onSurfaceVariant),
      ],
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.onTap,
    this.busy = false,
    this.accent = false,
  });
  final IconData icon;
  final VoidCallback onTap;
  final bool busy;
  final bool accent;
  @override
  Widget build(BuildContext context) => Material(
    color: accent ? RentingColors.accent : Colors.white,
    shape: const CircleBorder(),
    elevation: 4,
    shadowColor: Colors.black26,
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: SizedBox(
        width: 44,
        height: 44,
        child: Center(
          child: busy
              ? SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: accent ? Colors.white : RentingColors.accent,
                  ),
                )
              : Icon(icon, size: 20, color: accent ? Colors.white : RentingColors.ink),
        ),
      ),
    ),
  );
}
