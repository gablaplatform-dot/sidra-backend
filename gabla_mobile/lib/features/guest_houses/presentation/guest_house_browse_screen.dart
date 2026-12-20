import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as maps;
import 'package:url_launcher/url_launcher.dart';
import '../../../core/widgets/directory_widgets.dart';

import '../../../core/theme/font_group.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../auth/application/session_controller.dart';
import '../../coins/coin_wallet.dart';
import '../../nearby/presentation/nearby_map.dart'
    show googleMapsConfiguredProvider;
import '../../ride/data/device_location_service.dart';
import '../../shop/presentation/listing_detail_shimmer.dart';
import '../../shop/presentation/product_gallery.dart';
import '../application/guest_house_providers.dart';
import '../domain/guest_house.dart';
import 'stay_widgets.dart';

class GuestHouseBrowseScreen extends ConsumerStatefulWidget {
  const GuestHouseBrowseScreen({super.key});

  @override
  ConsumerState<GuestHouseBrowseScreen> createState() =>
      _GuestHouseBrowseScreenState();
}

class _GuestHouseBrowseScreenState
    extends ConsumerState<GuestHouseBrowseScreen> {
  final _search = TextEditingController();
  StayQuery _query = (q: '', lat: null, lng: null, page: 1);
  bool _locating = false, _showMap = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _submit(String value) => setState(
    () => _query = (q: value.trim(), lat: _query.lat, lng: _query.lng, page: 1),
  );

  Future<void> _nearby() async {
    setState(() => _locating = true);
    try {
      final location = await const DeviceLocationService().currentLocation();
      if (mounted) {
        setState(
          () => _query = (
            q: _search.text.trim(),
            lat: location.lat,
            lng: location.lng,
            page: 1,
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Location unavailable. Search by neighbourhood instead.',
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _page(int page) => setState(
    () => _query = (q: _query.q, lat: _query.lat, lng: _query.lng, page: page),
  );

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(guestHouseSearchProvider(_query));
    final mapsAvailable =
        ref.watch(googleMapsConfiguredProvider).valueOrNull == true;
    final isHost =
        ref
            .watch(sessionControllerProvider)
            .valueOrNull
            ?.user
            .roles
            .contains('provider') ==
        true;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Guest Houses'),
        actions: [
          const CoinBalance(),
          IconButton(
            icon: const Icon(Icons.event_note_outlined),
            tooltip: 'My stays',
            onPressed: () => context.push('$stayRoot/bookings'),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async =>
            ref.refresh(guestHouseSearchProvider(_query).future),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 30),
          children: [
            Card.filled(
              color: stayInk,
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Find a place to stay',
                      style: AppTypography.of(
                        context,
                      ).display(size: 27, color: stayOnInk),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      onSubmitted: _submit,
                      style: TextStyle(color: colors.onSurface),
                      decoration: InputDecoration(
                        fillColor: colors.surface,
                        filled: true,
                        hintText: 'Search by name or area',
                        suffixIcon: IconButton(
                          tooltip: 'Search guest houses',
                          icon: const Icon(Icons.search),
                          onPressed: () => _submit(_search.text),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      children: [
                        TextButton.icon(
                          style: TextButton.styleFrom(
                            foregroundColor: stayOnInk,
                          ),
                          onPressed: _locating ? null : _nearby,
                          icon: const Icon(Icons.my_location, size: 18),
                          label: Text(
                            _locating ? 'Finding location…' : 'Near me',
                          ),
                        ),
                        if (mapsAvailable)
                          TextButton.icon(
                            style: TextButton.styleFrom(
                              foregroundColor: stayOnInk,
                            ),
                            onPressed: () =>
                                setState(() => _showMap = !_showMap),
                            icon: Icon(
                              _showMap
                                  ? Icons.view_list_outlined
                                  : Icons.map_outlined,
                              size: 18,
                            ),
                            label: Text(_showMap ? 'List' : 'Map'),
                          ),
                        if (isHost)
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: stayOnInk,
                            ),
                            onPressed: () => context.push(stayHostRoot),
                            child: const Text('Manage sites'),
                          ),
                        if (_query.lat != null)
                          TextButton(
                            style: TextButton.styleFrom(
                              foregroundColor: stayOnInk,
                            ),
                            onPressed: () => setState(
                              () => _query = (
                                q: _query.q,
                                lat: null,
                                lng: null,
                                page: 1,
                              ),
                            ),
                            child: const Text('All areas'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 14),
            AsyncValueView(
              value: result,
              onRetry: () => ref.invalidate(guestHouseSearchProvider(_query)),
              data: (context, data) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (data.items.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('No guest houses found. Try another area.'),
                    )
                  else if (_showMap && mapsAvailable)
                    _StayResultsMap(key: ValueKey(_query), sites: data.items)
                  else
                    for (final site in data.items) _SiteCard(site),
                  if (data.total > 20)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        TextButton(
                          onPressed: _query.page > 1
                              ? () => _page(_query.page - 1)
                              : null,
                          child: const Text('Previous'),
                        ),
                        Text('Page ${_query.page}'),
                        TextButton(
                          onPressed: _query.page * 20 < data.total
                              ? () => _page(_query.page + 1)
                              : null,
                          child: const Text('Next'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StayResultsMap extends StatefulWidget {
  const _StayResultsMap({super.key, required this.sites});
  final List<StaySite> sites;

  @override
  State<_StayResultsMap> createState() => _StayResultsMapState();
}

class _StayResultsMapState extends State<_StayResultsMap> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final selected =
        widget.sites.where((site) => site.id == _selected).firstOrNull ??
        widget.sites.first;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: SizedBox(
            height: 310,
            child: maps.GoogleMap(
              initialCameraPosition: maps.CameraPosition(
                target: maps.LatLng(selected.lat, selected.lng),
                zoom: 12,
              ),
              zoomControlsEnabled: false,
              mapToolbarEnabled: false,
              markers: {
                for (final site in widget.sites)
                  maps.Marker(
                    markerId: maps.MarkerId(site.id),
                    position: maps.LatLng(site.lat, site.lng),
                    icon: maps.BitmapDescriptor.defaultMarkerWithHue(
                      site.id == selected.id
                          ? maps.BitmapDescriptor.hueAzure
                          : maps.BitmapDescriptor.hueCyan,
                    ),
                    consumeTapEvents: true,
                    onTap: () => setState(() => _selected = site.id),
                  ),
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        _SiteCard(selected),
      ],
    );
  }
}

class _SiteCard extends StatelessWidget {
  const _SiteCard(this.site);
  final StaySite site;

  @override
  Widget build(BuildContext context) => Card.filled(
    clipBehavior: Clip.antiAlias,
    margin: const EdgeInsets.only(bottom: 14),
    child: InkWell(
      onTap: () => context.push('$stayRoot/site/${site.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StayPhoto(url: site.photo),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                StaySectionTitle(site.name),
                const SizedBox(height: 4),
                Text(
                  [
                    site.address,
                    if (site.distance != null) '${site.distance} km',
                  ].join(' · '),
                ),
                const SizedBox(height: 8),
                StayRates(hourly: site.hourlyFrom, daily: site.dailyFrom),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class GuestHouseDetailScreen extends ConsumerStatefulWidget {
  const GuestHouseDetailScreen({super.key, required this.siteId});
  final String siteId;

  @override
  ConsumerState<GuestHouseDetailScreen> createState() =>
      _GuestHouseDetailScreenState();
}

class _GuestHouseDetailScreenState
    extends ConsumerState<GuestHouseDetailScreen> {
  bool _busy = false;
  int _spent = 0;
  Timer? _feedback;

  @override
  void dispose() {
    _feedback?.cancel();
    super.dispose();
  }

  Future<void> _open(int cost) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final spent = await ref
          .read(guestHouseRepositoryProvider)
          .open(widget.siteId, cost);
      if (!mounted) return;
      ref.invalidate(coinWalletProvider);
      final details = guestHouseDetailsProvider(widget.siteId);
      ref.invalidate(details);
      await ref.read(details.future);
      if (!mounted) return;
      setState(() => _spent = spent);
      _feedback?.cancel();
      _feedback = Timer(const Duration(milliseconds: 1550), () {
        if (mounted) setState(() => _spent = 0);
      });
    } catch (error) {
      if (!mounted) return;
      ref.invalidate(guestHouseDetailsProvider(widget.siteId));
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(stayError(error))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = guestHouseDetailsProvider(widget.siteId);
    final details = ref.watch(provider);
    final signedIn = ref.watch(isSignedInProvider);
    if (_busy || details.isLoading) return const ListingDetailShimmer();
    final data = details.valueOrNull;
    if (data == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Guest house')),
        body: AsyncValueView(
          value: details,
          onRetry: () => ref.invalidate(provider),
          data: (_, _) => const SizedBox.shrink(),
        ),
      );
    }
    final site = data.site;
    final coins = data.cost == 1 ? 'coin' : 'coins';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Guest house'),
        actions: [
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            child: _spent > 0
                ? Semantics(
                    liveRegion: true,
                    child: Text('−$_spent ${_spent == 1 ? 'coin' : 'coins'}'),
                  )
                : const SizedBox.shrink(),
          ),
          const CoinBalance(),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: () async {
            if (!signedIn) {
              context.push(
                Uri(
                  path: '/login',
                  queryParameters: {'next': '$stayRoot/site/${site.id}'},
                ).toString(),
              );
            } else if (data.owned) {
              context.push(stayHostRoot);
            } else if (data.unlocked) {
              await context.push('$stayRoot/site/${site.id}/book');
              if (mounted) ref.invalidate(provider);
            } else if ((data.balance ?? 0) < data.cost) {
              await context.push(coinWalletPath);
              if (mounted) ref.invalidate(provider);
            } else {
              await _open(data.cost);
            }
          },
          child: Text(
            data.owned
                ? 'Manage rooms'
                : switch ((
                    signedIn,
                    data.unlocked,
                    (data.balance ?? 0) < data.cost,
                  )) {
                    (false, _, _) => 'Sign in to continue',
                    (true, true, _) => 'Choose dates and rooms',
                    (true, false, true) =>
                      'Top up to open · ${data.cost} $coins',
                    _ => 'Open guest house · ${data.cost} $coins',
                  },
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: StayPhoto(url: site.photo, aspectRatio: 1.45),
          ),
          const SizedBox(height: 16),
          Text(site.name, style: AppTypography.of(context).display(size: 28)),
          const SizedBox(height: 4),
          Text(site.address),
          const SizedBox(height: 10),
          StayRates(hourly: site.hourlyFrom, daily: site.dailyFrom),
          if (!data.unlocked) ...[
            const SizedBox(height: 16),
            Text('Open once to see the rooms, photos, rules and availability.'),
          ] else ...[
            if (site.host != null) ...[
              const SizedBox(height: 12),
              Text('Hosted by ${site.host}'),
            ],
            if (site.description.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(site.description),
            ],
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => launchUrl(
                  Uri.parse(
                    'https://www.google.com/maps/search/?api=1&query=${site.lat},${site.lng}',
                  ),
                  mode: LaunchMode.externalApplication,
                ),
                icon: const Icon(Icons.map_outlined),
                label: const Text('Open location in Maps'),
              ),
            ),
            const SizedBox(height: 8),
            const StaySectionTitle('Rooms'),
            const SizedBox(height: 8),
            for (final room in site.rooms) _RoomCard(room),
            if (site.rules.isNotEmpty) ...[
              const SizedBox(height: 12),
              const StaySectionTitle('House rules'),
              const SizedBox(height: 6),
              Text(site.rules),
            ],
          ],
        ],
      ),
    );
  }
}

class _RoomCard extends StatelessWidget {
  const _RoomCard(this.room);
  final StayRoom room;

  @override
  Widget build(BuildContext context) => Card.filled(
    clipBehavior: Clip.antiAlias,
    margin: const EdgeInsets.only(bottom: 12),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (room.photos.isNotEmpty)
          AspectRatio(
            aspectRatio: 1.8,
            child: ProductGallery(images: room.photos, radius: 12),
          )
        else
          const StayPhoto(),
        Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StaySectionTitle(room.name),
              Text('${room.roomType} · Up to ${room.capacity} guests'),
              const SizedBox(height: 6),
              StayRates(hourly: room.hourlyRate, daily: room.dailyRate),
              if (room.description.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(room.description),
              ],
              if (room.amenities.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    for (final amenity in room.amenities)
                      Chip(
                        label: Text(amenity),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                  ],
                ),
              ],
              if (room.availableFrom != null)
                Text('Available from ${stayTime(room.availableFrom!)}'),
              if (room.availableUntil != null)
                Text('Available until ${stayTime(room.availableUntil!)}'),
              if (room.booked.isNotEmpty)
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(
                    '${room.booked.length} booked ${room.booked.length == 1 ? 'period' : 'periods'}',
                  ),
                  childrenPadding: const EdgeInsets.only(bottom: 8),
                  children: [
                    for (final stay in room.booked)
                      DirectoryListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.event_busy_outlined),
                        title: Text(stayTime(stay.start)),
                        subtitle: Text('Until ${stayTime(stay.end)}'),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
