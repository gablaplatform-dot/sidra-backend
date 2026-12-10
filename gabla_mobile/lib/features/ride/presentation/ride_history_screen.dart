import '../../../core/widgets/async_value_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/money.dart';
import '../application/ride_providers.dart';
import '../domain/ride_trip.dart';
import 'ride_booking_theme.dart';

const _historyStatusLabel = {
  'searching': 'Searching',
  'matched': 'Matched',
  'arrived': 'Arrived',
  'in_progress': 'In progress',
  'completed': 'Completed',
  'cancelled_by_rider': 'Cancelled',
  'cancelled_by_driver': 'Cancelled by driver',
  'no_drivers_found': 'No drivers found',
};

class RideHistoryScreen extends ConsumerStatefulWidget {
  const RideHistoryScreen({super.key});

  @override
  ConsumerState<RideHistoryScreen> createState() => _RideHistoryScreenState();
}

class _RideHistoryScreenState extends ConsumerState<RideHistoryScreen> {
  late Future<List<RideTrip>> _future;

  @override
  void initState() {
    super.initState();
    _future = ref.read(rideRepositoryProvider).listMyTrips(limit: 50);
  }

  Future<void> _reload() async {
    final future = ref.read(rideRepositoryProvider).listMyTrips(limit: 50);
    setState(() => _future = future);
    await future;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RideBookingTheme.background,
      appBar: AppBar(
        backgroundColor: RideBookingTheme.background,
        foregroundColor: RideBookingTheme.textPrimary,
        elevation: 0,
        title: const Text('Ride History', style: RideBookingTheme.headline),
      ),
      body: RefreshIndicator(
        color: RideBookingTheme.accent,
        backgroundColor: RideBookingTheme.surface,
        onRefresh: _reload,
        child: FutureBuilder<List<RideTrip>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting && !snapshot.hasData) {
              return const PageLoadingPlaceholder(color: RideBookingTheme.surfaceRaised);
            }
            if (snapshot.hasError) {
              return ListView(
                children: [
                  const SizedBox(height: 120),
                  Center(
                    child: Text(
                      'Could not load your rides.',
                      style: RideBookingTheme.body.copyWith(
                        color: RideBookingTheme.textMuted,
                      ),
                    ),
                  ),
                ],
              );
            }
            final trips = snapshot.data ?? const [];
            if (trips.isEmpty) {
              return ListView(
                children: const [
                  SizedBox(height: 120),
                  Center(
                    child: Text(
                      'No rides yet.',
                      style: RideBookingTheme.caption,
                    ),
                  ),
                ],
              );
            }
            return ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: trips.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, index) => _TripRow(trip: trips[index]),
            );
          },
        ),
      ),
    );
  }
}

class _TripRow extends StatelessWidget {
  const _TripRow({required this.trip});
  final RideTrip trip;

  @override
  Widget build(BuildContext context) {
    final completed = trip.status == 'completed';
    final amount = completed ? trip.finalFare : trip.estimatedFare;
    final dateText = (trip.completedAt ?? trip.requestedAt);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: RideBookingTheme.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: RideBookingTheme.surfaceRaised,
              shape: BoxShape.circle,
            ),
            child: Icon(
              completed ? Icons.check_rounded : Icons.close_rounded,
              color: completed ? RideBookingTheme.accent : RideBookingTheme.danger,
              size: 20,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trip.dropoff?.address ?? 'Gabla Car',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    _historyStatusLabel[trip.status] ?? trip.status,
                    if (dateText != null) _shortDate(dateText),
                  ].join(' · '),
                  style: RideBookingTheme.caption,
                ),
              ],
            ),
          ),
          Text(
            formatUgx(amount),
            style: TextStyle(
              color: completed ? RideBookingTheme.accent : RideBookingTheme.textMuted,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ],
      ),
    );
  }
}

String _shortDate(String iso) {
  final date = DateTime.tryParse(iso);
  if (date == null) return '';
  const months = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  return '${months[date.month - 1]} ${date.day}';
}
