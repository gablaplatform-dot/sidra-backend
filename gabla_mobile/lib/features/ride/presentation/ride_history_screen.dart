import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/directory_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/money.dart';
import '../application/ride_providers.dart';
import '../domain/ride_trip.dart';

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
      backgroundColor: directoryCanvas,
      appBar: AppBar(
        backgroundColor: directoryCanvas,
        foregroundColor: directoryInk,
        elevation: 0,
        title: const Text('Ride History'),
      ),
      body: RefreshIndicator(
        color: directoryInk,
        backgroundColor: Colors.white,
        onRefresh: _reload,
        child: FutureBuilder<List<RideTrip>>(
          future: _future,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData) {
              return const PageLoadingPlaceholder(color: directoryPanel);
            }
            if (snapshot.hasError) {
              return ListView(
                children: [
                  const SizedBox(height: 120),
                  Center(
                    child: Text(
                      'Could not load your rides.',
                      style: const TextStyle(color: directoryMuted),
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
                      style: TextStyle(color: directoryMuted),
                    ),
                  ),
                ],
              );
            }
            return ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: trips.length,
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
    return DirectoryListTile(
      leading: DirectoryTileIcon(
        icon: Icon(completed ? Icons.check_rounded : Icons.close_rounded),
        fill: completed ? const Color(0xFFD9F4EE) : const Color(0xFFFFE4E5),
        ink: completed ? const Color(0xFF006C58) : const Color(0xFF9F2935),
      ),
      title: Text(trip.dropoff?.address ?? 'Gabla Car'),
      subtitle: Text(
        [
          _historyStatusLabel[trip.status] ?? 'Status unavailable',
          if (dateText != null) _shortDate(dateText),
        ].join(' · '),
      ),
      trailing: Text(
        formatUgx(amount),
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    );
  }
}

String _shortDate(String iso) {
  final date = DateTime.tryParse(iso);
  if (date == null) return '';
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${months[date.month - 1]} ${date.day}';
}

