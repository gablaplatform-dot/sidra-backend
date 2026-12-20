import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/features/nearby/presentation/nearby_map.dart';
import 'package:gabla_mobile/core/location/journey_map.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/ride/application/ride_flow_controller.dart';
import 'package:gabla_mobile/features/ride/application/ride_providers.dart';
import 'package:gabla_mobile/features/ride/data/ride_repository.dart';
import 'package:gabla_mobile/features/ride/domain/nearby_driver.dart';
import 'package:gabla_mobile/features/ride/domain/ride_estimate.dart';
import 'package:gabla_mobile/features/ride/domain/ride_location.dart';
import 'package:gabla_mobile/features/ride/domain/ride_trip.dart';
import 'package:gabla_mobile/features/ride/presentation/ride_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const pickup = RideLocation(lat: 0.3, lng: 32.5, address: 'Kampala');
const dropoff = RideLocation(lat: 0.4, lng: 32.7, address: 'Ntinda');
const changed = RideLocation(lat: 0.5, lng: 32.8, address: 'Bukoto');
const driver = NearbyDriver(
  id: 'driver-1',
  lat: 0.31,
  lng: 32.52,
  name: 'Grace',
  vehicleModel: 'Toyota Corolla',
  licensePlate: 'UBA 123K',
);
const matched = RideTrip(
  id: 'trip-1',
  status: 'matched',
  vehicleType: 'car',
  pickup: pickup,
  dropoff: changed,
  estimatedFare: 16000,
  driver: RideDriver(
    name: 'Grace',
    vehicleModel: 'Toyota Corolla',
    licensePlate: 'UBA 123K',
  ),
);
const offered = RideTrip(
  id: 'trip-1',
  status: 'matched',
  vehicleType: 'car',
  riderConfirmedAt: 'sent',
);
const accepted = RideTrip(
  id: 'trip-1',
  status: 'matched',
  vehicleType: 'car',
  riderConfirmedAt: 'sent',
  acceptedAt: 'accepted',
);

class _Repository extends RideRepository {
  _Repository()
    : super(
        ApiClient(
          getToken: () => null,
          onTokenRenewed: (_) {},
          onUnauthorized: () {},
        ),
      );

  final estimates = <Completer<RideEstimate>>[];
  final creation = Completer<RideTrip>();
  int createCount = 0;
  String? driverId;
  RideLocation? requestedDropoff;
  RideTrip fetched = offered;
  final recent = <RideTrip>[];

  @override
  Future<RideEstimate> estimate({
    required String vehicleType,
    required RideLocation pickup,
    required RideLocation dropoff,
  }) {
    final c = Completer<RideEstimate>();
    estimates.add(c);
    return c.future;
  }

  @override
  Future<List<NearbyDriver>> nearbyDrivers({
    required String vehicleType,
    required RideLocation pickup,
  }) async => [driver];

  @override
  Future<RideTrip> createTrip({
    required String vehicleType,
    required RideLocation pickup,
    required RideLocation dropoff,
    required String paymentMethod,
    String? phone,
    String? preferredDriverId,
  }) {
    expect(paymentMethod, 'cash');
    driverId = preferredDriverId;
    requestedDropoff = dropoff;
    createCount++;
    return creation.future;
  }

  @override
  Future<RideTrip> confirmTrip(String tripId) async => offered;

  @override
  Future<RideTrip> fetchTrip(String tripId) async => fetched;

  @override
  Future<List<RideTrip>> listMyTrips({int limit = 20}) async => recent;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('review fare, preview driver, request once, then confirm', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 940);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repo = _Repository();
    final c = ProviderContainer(
      overrides: [
        rideRepositoryProvider.overrideWithValue(repo),
        isSignedInProvider.overrideWith((_) => true),
        googleMapsConfiguredProvider.overrideWith((_) async => true),
        journeyNativeMapProvider.overrideWithValue(
          (_) => const ColoredBox(color: Colors.grey),
        ),
      ],
    );
    addTearDown(c.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: c,
        child: const MaterialApp(home: RideScreen()),
      ),
    );
    await tester.pumpAndSettle();
    final flow = c.read(rideFlowControllerProvider.notifier);
    flow.setPickup(pickup);
    flow.setDropoff(dropoff);
    await tester.pump();
    await tester.tap(find.text('See fares'));
    await tester.pump();
    flow.setDropoff(changed);
    repo.estimates.first.complete(const RideEstimate(fare: 9000));
    await tester.pumpAndSettle();
    expect(find.text('See fares'), findsOneWidget);
    expect(c.read(rideFlowControllerProvider).estimates, isEmpty);
    await tester.tap(find.text('See fares'));
    await tester.pump();
    repo.estimates.last.complete(const RideEstimate(fare: 16000));
    await tester.pumpAndSettle();
    final request = find.textContaining('Request car');
    expect(request, findsOneWidget);
    final grace = find.text('Grace').hitTestable();
    await tester.dragUntilVisible(
      grace,
      find.byType(ListView).first,
      const Offset(0, -140),
    );
    await tester.tap(grace);
    await tester.pumpAndSettle();
    expect(repo.createCount, 0);
    expect(c.read(rideFlowControllerProvider).preferredDriverId, 'driver-1');
    await tester.tap(request);
    // Even two actions in the same frame cannot create two ride requests.
    unawaited(flow.requestRide(paymentMethod: 'cash'));
    expect(repo.createCount, 1);
    expect(repo.driverId, 'driver-1');
    expect(repo.requestedDropoff, same(changed));
    repo.creation.complete(matched);
    await tester.pumpAndSettle();
    expect(find.text('Confirm ride'), findsOneWidget);
    await tester.tap(find.text('Confirm ride'));
    await tester.pumpAndSettle();
    expect(
      rideStatusLabel(c.read(rideFlowControllerProvider).trip!),
      'Waiting for your driver to accept…',
    );
    repo.fetched = accepted;
    await tester.pump(const Duration(seconds: 4));
    expect(
      rideStatusLabel(c.read(rideFlowControllerProvider).trip!),
      'Your driver is on the way',
    );
    repo.fetched = const RideTrip(
      id: 'trip-1',
      status: 'completed',
      vehicleType: 'car',
      finalFare: 16000,
    );
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.text('Book another ride'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test(
    'an uncertain creation checks recent trips before allowing a retry',
    () async {
      final repo = _Repository();
      final c = ProviderContainer(
        overrides: [rideRepositoryProvider.overrideWithValue(repo)],
      );
      addTearDown(c.dispose);
      final flow = c.read(rideFlowControllerProvider.notifier);
      await Future<void>.delayed(Duration.zero);
      flow.setPickup(pickup);
      flow.setDropoff(dropoff);
      final quote = flow.fetchEstimates();
      repo.estimates.single.complete(const RideEstimate(fare: 16000));
      await quote;
      final submit = flow.requestRide(paymentMethod: 'cash');
      repo.creation.completeError(StateError('response lost'));
      await submit;
      await flow.requestRide(paymentMethod: 'cash');
      expect(repo.createCount, 1);
      repo.recent.add(matched);
      repo.fetched = matched;
      await flow.resumeActiveRide();
      expect(c.read(rideFlowControllerProvider).trip?.id, 'trip-1');
      expect(c.read(rideFlowControllerProvider).stage, RideStage.confirming);
    },
  );
}
