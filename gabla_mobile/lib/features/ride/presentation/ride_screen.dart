import '../../../core/network/api_exception.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/recovery_notice.dart';
import 'package:flutter/material.dart';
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
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              friendlyErrorMessage(
                e,
                fallback:
                    'We couldn’t find your location. Set your pickup manually or check location settings.',
              ),
            ),
          ),
        );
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
        switch (s.trip?.status) {
          'searching' => 'We’re looking for an available driver.',
          'matched' =>
            s.trip!.isAwaitingDriverAcceptance
                ? 'Your request was sent. We’ll update this screen when the driver responds.'
                : 'Check the car and number plate before boarding.',
          'no_drivers_found' =>
            'No one accepted this request. You can book another ride.',
          _ => 'Follow your ride and see your fare here.',
        },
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
              onPressed:
                  s.loading ||
                      (s.stage == RideStage.confirming &&
                          s.trackingError != null)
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
                    ? flow.previewDriver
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
                onPressed: _locating || s.stage != RideStage.setup
                    ? null
                    : _gps,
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
                            MobilityStageSwitcher(
                              style: style,
                              stageKey: s.stage.name,
                              child: switch (s.stage) {
                                RideStage.setup => _setup(s),
                                RideStage.choosing => _choosing(s),
                                RideStage.confirming => _confirm(s),
                                RideStage.live => _live(s),
                              },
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
      onPressed:
          s.loading ||
              s.restoring ||
              s.resumeError != null ||
              s.pickup == null ||
              s.dropoff == null
          ? null
          : flow.fetchEstimates,
      loading: s.loading,
    ),
    RideStage.choosing => (
      label: s.estimates[s.vehicleType]?.fare != null
          ? 'Request car · ${formatUgx(s.estimates[s.vehicleType]?.fare)}'
          : 'Request car',
      onPressed: _requestRideAction(s),
      loading: s.loading,
    ),
    RideStage.confirming => (
      label: 'Confirm ride',
      onPressed: s.loading || s.trackingError != null ? null : flow.confirm,
      loading: s.loading,
    ),
    RideStage.live =>
      s.trip != null && s.trip!.isTerminal
          ? (label: 'Book another ride', onPressed: flow.reset, loading: false)
          : null,
  };

  Widget _choosing(RideFlowState s) {
    final quote = s.estimates[s.vehicleType];
    NearbyDriver? selected;
    for (final driver in s.nearbyDrivers) {
      if (driver.id == s.preferredDriverId) selected = driver;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _bookingSummary(
          s,
          fare: quote?.fare,
          distance: quote?.distanceKm,
          minutes: quote?.durationMin,
          edit: s.loading ? null : flow.editRoute,
        ),
        const SizedBox(height: 20),
        if (selected != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: _nearbyDriverTile(s, selected, preview: true),
          ),
        Text(
          'Drivers near you',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 4),
        Text(
          'Tap a driver or map pin to preview. Or let Gabla select a driver.',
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

  Widget _nearbyDriverTile(
    RideFlowState s,
    NearbyDriver d, {
    bool preview = false,
  }) {
    final c = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 0,
      color: s.preferredDriverId == d.id
          ? c.primaryContainer
          : c.surfaceContainerHighest,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: DirectoryListTile(
        onTap: s.loading || preview ? null : () => flow.previewDriver(d.id),
        leading: CircleAvatar(
          radius: 22,
          backgroundColor: c.primaryContainer,
          foregroundImage: d.avatarUrl != null
              ? NetworkImage(d.avatarUrl!)
              : null,
          child: d.avatarUrl == null ? const Icon(Icons.person_outline) : null,
        ),
        title: Text(
          preview ? 'Selected: ${d.name ?? 'Driver'}' : d.name ?? 'Driver',
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          [
            if (d.vehicleModel != null) d.vehicleModel!,
            if (d.licensePlate != null) d.licensePlate!,
          ].join('  ·  '),
        ),
        trailing: preview
            ? IconButton(
                tooltip: 'Clear driver selection',
                onPressed: s.loading ? null : () => flow.previewDriver(null),
                icon: const Icon(Icons.close),
              )
            : Column(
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

  VoidCallback? _requestRideAction(RideFlowState s) =>
      s.loading ||
          s.restoring ||
          s.resumeError != null ||
          s.estimates[s.vehicleType]?.fare == null
      ? null
      : () {
          if (!ref.read(isSignedInProvider)) {
            context.push('/login?next=%2Fride');
            return;
          }
          flow.requestRide(paymentMethod: 'cash');
        };

  Widget _bookingSummary(
    RideFlowState s, {
    required double? fare,
    required double? distance,
    required int? minutes,
    VoidCallback? edit,
  }) {
    final c = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    Widget stop(IconData icon, String label, String? address) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 19, color: c.primary),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: text.labelSmall),
              Text(address ?? 'Not available', style: text.bodyMedium),
            ],
          ),
        ),
      ],
    );
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: c.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Gabla Car · 4 seats',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                if (s.stage == RideStage.choosing)
                  TextButton(onPressed: edit, child: const Text('Edit route')),
              ],
            ),
            const SizedBox(height: 8),
            stop(Icons.trip_origin, 'Pickup', s.pickup?.address),
            const SizedBox(height: 8),
            stop(Icons.location_on_outlined, 'Destination', s.dropoff?.address),
            const Divider(height: 22),
            Text('Estimated fare', style: text.labelSmall),
            Text(formatUgx(fare), style: text.titleLarge),
            const SizedBox(height: 4),
            Text(
              [
                if (s.stage == RideStage.choosing ||
                    s.trip?.paymentMethod == 'cash')
                  'Pay in cash',
                if (distance != null) '${distance.toStringAsFixed(1)} km',
                if (minutes != null) '${minutes} min',
              ].join(' · '),
              style: text.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _confirm(RideFlowState s) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _driver(s),
      const SizedBox(height: 18),
      _bookingSummary(
        s,
        fare: s.trip?.estimatedFare,
        distance: s.trip?.estimatedDistanceKm,
        minutes: s.trip?.estimatedDurationMin,
      ),
      const SizedBox(height: 16),
      TextButton(
        onPressed: s.loading || s.trackingError != null ? null : _cancel,
        child: const Text('Cancel request'),
      ),
    ],
  );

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
              onPressed: s.loading || s.trackingError != null ? null : _cancel,
              child: const Text('Cancel ride'),
            ),
          ),
      ],
    );
  }

  Widget _button(
    String text,
    VoidCallback? tap, {
    bool loading = false,
  }) => SizedBox(
    width: double.infinity,
    height: 54,
    child: FilledButton(
      onPressed: tap,
      style: FilledButton.styleFrom(
        elevation: 2,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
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
  'matched' =>
    trip.riderConfirmedAt == null
        ? 'Review your driver'
        : trip.isAwaitingDriverAcceptance
        ? 'Waiting for your driver to accept…'
        : 'Your driver is on the way',
  'arrived' => 'Your driver has arrived',
  'in_progress' => 'On your way',
  'completed' => 'You have arrived',
  'no_drivers_found' => 'No drivers available',
  'cancelled_by_rider' || 'cancelled_by_driver' => 'Ride cancelled',
  _ => trip.status.replaceAll('_', ' '),
};
