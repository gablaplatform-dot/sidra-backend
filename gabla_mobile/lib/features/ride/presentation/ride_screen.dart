import '../../../core/network/api_exception.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/recovery_notice.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/font_group.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/widgets/directory_widgets.dart';
import '../../../core/location/google_place_picker.dart';
import '../../../core/location/journey_map.dart';
import '../../../core/location/map_mode.dart';
import '../../../core/mobility/mobility_layout.dart';
import '../../../core/theme/app_theme_style.dart';
import '../../../core/utils/money.dart';
import '../../auth/application/session_controller.dart';
import '../../settings/application/theme_controller.dart';
import '../application/ride_flow_controller.dart';
import '../application/ride_providers.dart';
import '../domain/nearby_driver.dart';
import '../domain/ride_location.dart';
import '../domain/ride_trip.dart';

class RideScreen extends ConsumerStatefulWidget {
  const RideScreen({super.key});
  @override
  ConsumerState<RideScreen> createState() => _RideScreenState();
}

class _RideScreenState extends ConsumerState<RideScreen> {
  bool _locating = false;
  double _sheetExtent = .48;

  RideFlowController get flow => ref.read(rideFlowControllerProvider.notifier);
  Future<void> _place(bool pickup) async {
    final state = ref.read(rideFlowControllerProvider);
    final point = await pickGoogleLocation(
      context,
      title: pickup ? 'Choose your pickup' : 'Where are you going?',
      initial: pickup ? state.pickup : state.dropoff,
    );
    if (!mounted || point == null) return;
    if (pickup) {
      flow.setPickup(point);
    } else {
      flow.setDropoff(point);
    }
  }

  Future<void> _gps() async {
    setState(() => _locating = true);
    try {
      final point = await ref
          .read(deviceLocationServiceProvider)
          .currentLocation();
      if (mounted) flow.setPickup(point);
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(friendlyErrorMessage(e, fallback: 'We couldn’t find your location. Set your pickup manually or check location settings.'))));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _cancel() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cancel this ride?'),
        content: const Text('Your current ride request will be cancelled.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep ride'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Cancel ride'),
          ),
        ],
      ),
    );
    if (yes == true && mounted) await flow.cancel();
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(rideFlowControllerProvider);
    final style = ref.watch(themeControllerProvider.select((p) => p.style));
    final driver = s.trip?.driver;
    final titles = switch (s.stage) {
      RideStage.setup => (
        'Where are you\ngoing?',
        'Choose a pickup and destination to see your fare.',
      ),
      RideStage.choosing => (
        'Review your\nride',
        'Check your route and estimated fare before you request.',
      ),
      RideStage.confirming => (
        'Review your\ndriver',
        'Confirm the ride to send the request to this driver.',
      ),
      RideStage.live => (
        s.trip != null ? rideStatusLabel(s.trip!) : 'Finding your ride',
        'Your journey, with every update in one place.',
      ),
    };
    final c = Theme.of(context).colorScheme;
    final action = _primaryAction(s);
    return Scaffold(
      extendBodyBehindAppBar: true,
      resizeToAvoidBottomInset: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: Padding(
          padding: const EdgeInsets.all(6),
          child: Material(
            color: c.surface,
            shape: const CircleBorder(),
            child: BackButton(
              onPressed: s.loading
                  ? null
                  : () {
                      switch (s.stage) {
                        case RideStage.choosing:
                          flow.editRoute();
                          break;
                        case RideStage.confirming:
                          flow.backToChoosing();
                          break;
                        case RideStage.setup:
                        case RideStage.live:
                          if (context.canPop()) {
                            context.pop();
                          } else {
                            context.go('/home');
                          }
                          break;
                      }
                    },
            ),
          ),
        ),
        title: Material(
          color: c.surface,
          borderRadius: BorderRadius.circular(24),
          child: const Padding(
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Text('Book a ride', style: TextStyle(fontSize: 16)),
          ),
        ),
        actions: [
          const MapModeButton(compact: true),
          const SizedBox(width: 8),
          CircleAvatar(
            backgroundColor: c.surface,
            child: IconButton(
              tooltip: 'Profile',
              onPressed: () => context.push('/ride/profile'),
              icon: const Icon(Icons.person_outline_rounded),
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            backgroundColor: c.surface,
            child: IconButton(
              tooltip: 'Design Studio',
              onPressed: () => context.push('/settings/appearance'),
              icon: const Icon(Icons.tune),
            ),
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) => Stack(
          children: [
            Positioned.fill(
              child: JourneyMap(
                pickup: s.pickup,
                dropoff: s.dropoff,
                bottomPadding: constraints.maxHeight * _sheetExtent,
                polyline: s.trip?.routePolyline,
                driver: driver?.lat != null && driver?.lng != null
                    ? RideLocation(
                        lat: driver!.lat!,
                        lng: driver.lng!,
                        address: driver.name ?? 'Your driver',
                      )
                    : null,
                nearbyDrivers: s.stage == RideStage.choosing
                    ? s.nearbyDrivers
                    : const [],
                onNearbyDriverTap: s.stage == RideStage.choosing && !s.loading
                    ? (driverId) {
                        for (final d in s.nearbyDrivers) {
                          if (d.id == driverId) {
                            _requestWithDriver(d);
                            break;
                          }
                        }
                      }
                    : null,
                onTap: s.stage == RideStage.setup
                    ? (point) async {
                        final location = await pickGoogleLocation(
                          context,
                          title: s.pickup == null
                              ? 'Confirm pickup'
                              : 'Confirm destination',
                          initial: RideLocation(
                            lat: point.latitude,
                            lng: point.longitude,
                            address: 'Selected map point',
                          ),
                        );
                        if (location != null && mounted) {
                          if (ref.read(rideFlowControllerProvider).pickup ==
                              null) {
                            flow.setPickup(location);
                          } else {
                            flow.setDropoff(location);
                          }
                        }
                      }
                    : null,
              ),
            ),
            Positioned(
              right: 16,
              bottom: constraints.maxHeight * _sheetExtent + 16,
              child: FloatingActionButton.small(
                heroTag: 'ride-gps',
                tooltip: 'Use my location',
                onPressed: _locating ? null : _gps,
                backgroundColor: c.surface,
                foregroundColor: c.onSurface,
                child: _locating
                    ? const CircularProgressIndicator(strokeWidth: 2)
                    : const Icon(Icons.my_location),
              ),
            ),
            NotificationListener<DraggableScrollableNotification>(
              onNotification: (notification) {
                if ((_sheetExtent - notification.extent).abs() > .01)
                  setState(() => _sheetExtent = notification.extent);
                return false;
              },
              child: DraggableScrollableSheet(
                initialChildSize: .48,
                minChildSize: .24,
                maxChildSize: .9,
                snap: true,
                snapSizes: const [.24, .48, .9],
                builder: (context, controller) => Material(
                  color: c.surface,
                  elevation: 18,
                  borderRadius: BorderRadius.vertical(
                    top: Radius.circular(switch (style) {
                      AppThemeStyle.editorial => 8,
                      AppThemeStyle.cinematic => 18,
                      AppThemeStyle.orbit => 40,
                      _ => 30,
                    }),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      Expanded(
                        child: ListView(
                          controller: controller,
                          padding: const EdgeInsets.fromLTRB(22, 10, 22, 20),
                          children: [
                            Center(
                              child: Container(
                                width: 44,
                                height: 4,
                                margin: const EdgeInsets.only(bottom: 18),
                                decoration: BoxDecoration(
                                  color: c.outlineVariant,
                                  borderRadius: BorderRadius.circular(3),
                                ),
                              ),
                            ),
                            Text(
                              titles.$1.replaceAll('\n', ' '),
                              style: AppTypography.of(context).display(
                                size: style == AppThemeStyle.editorial
                                    ? 30
                                    : 26,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              titles.$2,
                              style: TextStyle(
                                fontSize: 12,
                                color: c.onSurfaceVariant,
                              ),
                            ),
                            const SizedBox(height: 16),
                            _progress(s.stage),
                            const SizedBox(height: 20),
                            MobilityStageSwitcher(
                              style: style,
                              stageKey: s.stage.name,
                              child: switch (s.stage) {
                                RideStage.setup => _setup(s),
                                RideStage.choosing => _choosing(s, style),
                                RideStage.confirming => _confirm(s),
                                RideStage.live => _live(s),
                              },
                            ),
                            if (s.restoring)
                              const Padding(
                                padding: EdgeInsets.only(top: 12),
                                child: Text('Checking your previous ride…'),
                              ),
                            if (s.resumeError != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: RecoveryNotice(
                                  title: 'Couldn’t check your previous ride',
                                  message: s.resumeError!,
                                  onRetry: flow.resumeActiveRide,
                                  actionLabel: 'Check again',
                                ),
                              ),
                            if (s.trackingError != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: RecoveryNotice(
                                  title: 'Live updates paused',
                                  message: s.trackingError!,
                                  icon: Icons.sync_problem_rounded,
                                ),
                              ),
                            if (s.error != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: RecoveryNotice(
                                  title: 'Couldn’t complete this step',
                                  message: s.error!,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (action != null)
                        Container(
                          padding: EdgeInsets.fromLTRB(
                            22,
                            14,
                            22,
                            MediaQuery.paddingOf(context).bottom + 18,
                          ),
                          decoration: BoxDecoration(
                            color: c.surface,
                            border: Border(
                              top: BorderSide(
                                color: c.outlineVariant.withValues(alpha: .5),
                              ),
                            ),
                          ),
                          child: _button(
                            action.label,
                            action.onPressed,
                            loading: action.loading,
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _progress(RideStage stage) => Row(
    children: [
      for (var i = 0; i < 4; i++)
        Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 5),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 300),
              height: 3,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(8),
                color: i <= stage.index
                    ? Theme.of(context).colorScheme.primary
                    : Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
        ),
    ],
  );
  Widget _setup(RideFlowState s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      JourneyField(
        label: 'Pickup',
        value: s.pickup?.address ?? 'Choose your starting point',
        icon: Icons.trip_origin,
        onTap: () => _place(true),
        trailing: IconButton(
          tooltip: 'Use current location',
          onPressed: _locating ? null : _gps,
          icon: _locating
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.my_location, size: 20),
        ),
      ),
      Padding(
        padding: const EdgeInsets.only(left: 24),
        child: Container(
          height: 18,
          width: 1,
          alignment: Alignment.centerLeft,
          child: const Icon(Icons.more_vert, size: 16),
        ),
      ),
      JourneyField(
        label: 'Destination',
        value: s.dropoff?.address ?? 'Where are you going?',
        icon: Icons.location_on_outlined,
        onTap: () => _place(false),
      ),
      const SizedBox(height: 12),
      const Text(
        'Choose exact locations with search or a satellite map pin.',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11, height: 1.5),
      ),
    ],
  );

  /// The one primary call-to-action for the current stage, pinned as a
  /// sticky footer below the scrollable sheet content (instead of sitting at
  /// the end of a long scrollable list) so it is always clearly visible.
  ({String label, VoidCallback? onPressed, bool loading})? _primaryAction(
    RideFlowState s,
  ) => switch (s.stage) {
    RideStage.setup => (
      label: 'See fares',
      onPressed: s.loading || s.restoring || s.resumeError != null || s.pickup == null || s.dropoff == null
          ? null
          : flow.fetchEstimates,
      loading: s.loading,
    ),
    RideStage.choosing => (
      label: 'Request car',
      onPressed: _requestRideAction(s),
      loading: s.loading,
    ),
    RideStage.confirming => (
      label: 'Confirm ride',
      onPressed: s.loading ? null : flow.confirm,
      loading: s.loading,
    ),
    RideStage.live => s.trip != null && s.trip!.isTerminal
        ? (label: 'Book another ride', onPressed: flow.reset, loading: false)
        : null,
  };

  Widget _choosing(RideFlowState s, AppThemeStyle style) {
    final options = [
      for (final t in rideVehicleTypes)
        if (s.estimates[t] != null) _vehicle(s, t, style),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Choose your ride',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            TextButton(
              onPressed: s.loading ? null : flow.editRoute,
              child: const Text('Edit route'),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (style == AppThemeStyle.discover || style == AppThemeStyle.orbit)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final option in options)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: SizedBox(width: 190, child: option),
                  ),
              ],
            ),
          )
        else
          ...options,
        const SizedBox(height: 24),
        Row(
          children: [
            const Icon(Icons.payments_outlined, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Payment: Cash',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Drivers near you',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          'Tap a driver to request them directly. Payment is cash.',
          style: TextStyle(
            fontSize: 12,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        if (s.nearbyDriversLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else if (s.nearbyDriversError != null)
          RecoveryNotice(
            title: 'Couldn’t check for drivers',
            message: s.nearbyDriversError!,
            onRetry: flow.loadNearbyDrivers,
          )
        else if (s.nearbyDrivers.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'No drivers nearby right now. Tap "Request car" below and we\'ll keep looking.',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          )
        else
          for (final d in s.nearbyDrivers) _nearbyDriverTile(s, d),
      ],
    );
  }

  Widget _nearbyDriverTile(RideFlowState s, NearbyDriver d) {
    final c = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: c.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: DirectoryListTile(
        onTap: s.loading ? null : () => _requestWithDriver(d),
        leading: CircleAvatar(
          radius: 22,
          backgroundColor: c.primaryContainer,
          foregroundImage: d.avatarUrl != null
              ? NetworkImage(d.avatarUrl!)
              : null,
          child: d.avatarUrl == null
              ? const Icon(Icons.person_outline)
              : null,
        ),
        title: Text(
          d.name ?? 'Driver',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            if (d.vehicleModel != null) d.vehicleModel!,
            if (d.licensePlate != null) d.licensePlate!,
          ].join('  ·  '),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (d.ratingAvg != null)
              Text('★ ${d.ratingAvg!.toStringAsFixed(1)}'),
            if (d.distanceKm != null)
              Text(
                '${d.distanceKm!.toStringAsFixed(1)} km',
                style: TextStyle(fontSize: 11, color: c.onSurfaceVariant),
              ),
          ],
        ),
      ),
    );
  }

  void _requestWithDriver(NearbyDriver d) {
    if (!ref.read(isSignedInProvider)) {
      context.push('/login?next=%2Fride');
      return;
    }
    flow.requestRide(paymentMethod: 'cash', preferredDriverId: d.id);
  }

  VoidCallback? _requestRideAction(RideFlowState s) => s.loading
      ? null
      : () {
          if (!ref.read(isSignedInProvider)) {
            context.push('/login?next=%2Fride');
            return;
          }
          flow.requestRide(paymentMethod: 'cash');
        };

  Widget _vehicle(RideFlowState s, String t, AppThemeStyle style) {
    final selected = s.vehicleType == t,
        e = s.estimates[t]!,
        c = Theme.of(context).colorScheme;
    final tile = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: c.primary.withValues(alpha: .09),
                borderRadius: BorderRadius.circular(18),
              ),
              child: Icon(
                Icons.directions_car_filled,
                size: 34,
                color: c.primary,
              ),
            ),
            const Spacer(),
            Icon(
              selected ? Icons.check_circle : Icons.circle_outlined,
              color: selected ? c.primary : c.outline,
              size: 20,
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Gabla Car',
          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          [
            if (e.distanceKm != null) '${e.distanceKm!.toStringAsFixed(1)} km',
            if (e.durationMin != null) '${e.durationMin} min journey',
            '4 seats',
          ].join(' · '),
          style: TextStyle(fontSize: 11, color: c.onSurfaceVariant),
        ),
        const SizedBox(height: 9),
        Text(
          formatUgx(e.fare),
          style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedContainer(
        duration: Duration(
          milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 240,
        ),
        decoration: BoxDecoration(
          color: selected ? c.primaryContainer : c.surfaceContainerLow,
          borderRadius: BorderRadius.circular(
            style == AppThemeStyle.editorial
                ? 4
                : style == AppThemeStyle.orbit
                ? 28
                : 18,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            HapticFeedback.selectionClick();
            flow.selectVehicle(t);
          },
          child: Padding(padding: const EdgeInsets.all(16), child: tile),
        ),
      ),
    );
  }

  Widget _confirm(RideFlowState s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _driver(s),
      const SizedBox(height: 18),
      _tripStats(s),
      const SizedBox(height: 18),
      Text('Estimated fare', style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 4),
      Text(
        formatUgx(s.trip?.estimatedFare),
        style: Theme.of(context).textTheme.headlineMedium,
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: s.loading ? null : _cancel,
        child: const Text('Cancel request'),
      ),
    ],
  );

  Widget _tripStats(RideFlowState s) {
    final trip = s.trip;
    final c = Theme.of(context).colorScheme;
    Widget stat(IconData icon, String value, String label) => Expanded(
      child: Column(
        children: [
          Icon(icon, size: 18, color: c.primary),
          const SizedBox(height: 6),
          Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
          ),
          Text(label, style: TextStyle(fontSize: 10, color: c.onSurfaceVariant)),
        ],
      ),
    );
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: BoxDecoration(
        color: c.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          stat(
            Icons.route_outlined,
            trip?.estimatedDistanceKm != null
                ? '${trip!.estimatedDistanceKm!.toStringAsFixed(1)} km'
                : '—',
            'Distance',
          ),
          stat(
            Icons.schedule_outlined,
            trip?.estimatedDurationMin != null
                ? '${trip!.estimatedDurationMin} min'
                : '—',
            'Time',
          ),
          stat(
            Icons.sell_outlined,
            formatUgx(trip?.estimatedFare),
            'Price',
          ),
        ],
      ),
    );
  }
  Widget _driver(RideFlowState s) {
    final d = s.trip?.driver;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CircleAvatar(
              radius: 27,
              backgroundColor: Theme.of(context).colorScheme.primaryContainer,
              foregroundImage: d?.avatarUrl != null
                  ? NetworkImage(d!.avatarUrl!)
                  : null,
              child: d?.avatarUrl == null
                  ? const Icon(Icons.person_outline, size: 30)
                  : null,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    d?.name ?? 'Your driver',
                    style: const TextStyle(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                  Text(
                    [
                      if (d?.ratingAvg != null)
                        '★ ${d!.ratingAvg!.toStringAsFixed(1)}',
                      '4 seats',
                      if (d?.completedTripsCount != null)
                        '${d!.completedTripsCount} trips',
                    ].join('  ·  '),
                    style: const TextStyle(fontSize: 12),
                  ),
                  if (d?.vehicleModel != null)
                    Text(
                      d!.vehicleModel!,
                      style: const TextStyle(fontSize: 12),
                    ),
                ],
              ),
            ),
            if (d?.phone != null)
              IconButton.filledTonal(
                tooltip: 'Call driver',
                icon: const Icon(Icons.phone_outlined),
                onPressed: () => launchUrl(Uri(scheme: 'tel', path: d!.phone)),
              ),
          ],
        ),
        if (d?.licensePlate != null)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
              ),
              child: Row(
                children: [
                  const Icon(Icons.directions_car_outlined, size: 19),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      d!.licensePlate!,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _live(RideFlowState s) {
    final trip = s.trip;
    if (trip == null) return const PageLoadingPlaceholder();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MobilityActivityIcon(
          active: trip.status == 'searching',
          icon: trip.status == 'completed'
              ? Icons.check_circle_outline
              : trip.status == 'no_drivers_found'
              ? Icons.search_off
              : Icons.route,
        ),
        const SizedBox(height: 12),
        Text(
          rideStatusLabel(trip),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        const SizedBox(height: 20),
        if (trip.driver != null) _driver(s),
        const SizedBox(height: 16),
        Text(
          trip.status == 'completed' ? 'Final fare' : 'Estimated fare',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          formatUgx(
            trip.status == 'completed'
                ? trip.finalFare ?? trip.estimatedFare
                : trip.estimatedFare,
          ),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineMedium,
        ),
        if (trip.isCancellable)
          Padding(
            padding: const EdgeInsets.only(top: 20),
            child: OutlinedButton(
              onPressed: s.loading ? null : _cancel,
              child: const Text('Cancel ride'),
            ),
          ),
      ],
    );
  }

  Widget _button(String text, VoidCallback? tap, {bool loading = false}) =>
      SizedBox(
        width: double.infinity,
        height: 54,
        child: FilledButton(
          onPressed: tap,
          style: FilledButton.styleFrom(
            elevation: 2,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
            ),
            textStyle: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
          child: loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(child: Text(text)),
                    const SizedBox(width: 12),
                    const Icon(Icons.arrow_forward, size: 18),
                  ],
                ),
        ),
      );
}

String rideStatusLabel(RideTrip trip) => switch (trip.status) {
  'searching' => 'Finding your ride',
  'matched' => trip.isAwaitingDriverAcceptance
      ? 'Confirming your driver…'
      : 'Your driver is on the way',
  'arrived' => 'Your driver has arrived',
  'in_progress' => 'On your way',
  'completed' => 'You have arrived',
  'no_drivers_found' => 'No drivers available',
  'cancelled_by_rider' || 'cancelled_by_driver' => 'Ride cancelled',
  _ => trip.status.replaceAll('_', ' '),
};
