import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_exception.dart';
import '../domain/nearby_driver.dart';
import '../domain/ride_estimate.dart';
import '../domain/ride_location.dart';
import '../domain/ride_trip.dart';
import 'active_ride_store.dart';
import 'ride_providers.dart';

enum RideStage { setup, choosing, confirming, live }

const rideVehicleTypes = ['car'];

const _unset = Object();

/// Everything the ride screen needs to render, held in one place so the
/// screen itself stays a plain, stateless view of this state.
class RideFlowState {
  const RideFlowState({
    this.stage = RideStage.setup,
    this.pickup,
    this.dropoff,
    this.vehicleType,
    this.preferredDriverId,
    this.estimates = const {},
    this.trip,
    this.loading = false,
    this.error,
    this.nearbyDrivers = const [],
    this.nearbyDriversLoading = false,
    this.nearbyDriversError,
    this.restoring = false,
    this.resumeError,
    this.trackingError,
  });

  final RideStage stage;
  final RideLocation? pickup;
  final RideLocation? dropoff;
  final String? vehicleType;
  final String? preferredDriverId;
  final Map<String, RideEstimate> estimates;
  final RideTrip? trip;
  final bool loading;
  final String? error;
  final List<NearbyDriver> nearbyDrivers;
  final bool nearbyDriversLoading;
  final String? nearbyDriversError;
  final bool restoring;
  final String? resumeError;
  final String? trackingError;

  RideFlowState copyWith({
    RideStage? stage,
    Object? pickup = _unset,
    Object? dropoff = _unset,
    Object? vehicleType = _unset,
    Object? preferredDriverId = _unset,
    Map<String, RideEstimate>? estimates,
    Object? trip = _unset,
    bool? loading,
    Object? error = _unset,
    List<NearbyDriver>? nearbyDrivers,
    bool? nearbyDriversLoading,
    Object? nearbyDriversError = _unset,
    bool? restoring,
    Object? resumeError = _unset,
    Object? trackingError = _unset,
  }) {
    return RideFlowState(
      stage: stage ?? this.stage,
      pickup: identical(pickup, _unset) ? this.pickup : pickup as RideLocation?,
      dropoff: identical(dropoff, _unset)
          ? this.dropoff
          : dropoff as RideLocation?,
      vehicleType: identical(vehicleType, _unset)
          ? this.vehicleType
          : vehicleType as String?,
      preferredDriverId: identical(preferredDriverId, _unset)
          ? this.preferredDriverId
          : preferredDriverId as String?,
      estimates: estimates ?? this.estimates,
      trip: identical(trip, _unset) ? this.trip : trip as RideTrip?,
      loading: loading ?? this.loading,
      error: identical(error, _unset) ? this.error : error as String?,
      nearbyDrivers: nearbyDrivers ?? this.nearbyDrivers,
      nearbyDriversLoading: nearbyDriversLoading ?? this.nearbyDriversLoading,
      nearbyDriversError: identical(nearbyDriversError, _unset)
          ? this.nearbyDriversError
          : nearbyDriversError as String?,
      restoring: restoring ?? this.restoring,
      resumeError: identical(resumeError, _unset)
          ? this.resumeError
          : resumeError as String?,
      trackingError: identical(trackingError, _unset)
          ? this.trackingError
          : trackingError as String?,
    );
  }
}

const _pollInterval = Duration(milliseconds: 4000);

/// Drives the whole ride flow: setup -> choosing a vehicle -> confirming the
/// matched driver -> live tracking. Mirrors the stage machine in
/// `public_app/src/pages/Ride.jsx`, including resuming an in-progress trip
/// from `ActiveRideStore` on first load.
class RideFlowController extends Notifier<RideFlowState> {
  Timer? _pollTimer;
  bool _resumeInFlight = false;
  bool _checkRecentOnResume = false;
  bool _disposed = false;
  int _routeRevision = 0;
  int _nearbyRevision = 0;

  @override
  RideFlowState build() {
    ref.onDispose(() {
      _disposed = true;
      _pollTimer?.cancel();
    });
    unawaited(Future.microtask(resumeActiveRide));
    return const RideFlowState(restoring: true);
  }

  ActiveRideStore get _activeRideStore => ActiveRideStore();

  /// A temporary network failure does not mean the ride no longer exists.
  /// Keep its ID and require a status check before making another request.
  Future<void> resumeActiveRide() async {
    if (_disposed || _resumeInFlight) return;
    _resumeInFlight = true;
    state = state.copyWith(restoring: true, resumeError: null);
    try {
      final tripId = await _activeRideStore.get();
      if (_disposed) return;
      final repo = ref.read(rideRepositoryProvider);
      RideTrip? trip;
      if (tripId != null) {
        trip = await repo.fetchTrip(tripId);
      } else if (_checkRecentOnResume) {
        for (final candidate in await repo.listMyTrips()) {
          if (!candidate.isTerminal) {
            trip = await repo.fetchTrip(candidate.id);
            break;
          }
        }
      }
      if (_disposed) return;
      _checkRecentOnResume = false;
      if (trip == null) return;
      if (trip.isTerminal) {
        await _activeRideStore.clear();
        return;
      }
      state = state.copyWith(
        stage: _stageForTrip(trip),
        trip: trip,
        pickup: trip.pickup,
        dropoff: trip.dropoff,
      );
      await _activeRideStore.set(trip.id);
      if (!_disposed) _startPolling(trip.id);
    } catch (error) {
      if (_disposed) return;
      if (error is ApiException && error.code == 'TRIP_NOT_FOUND') {
        await _activeRideStore.clear();
      } else {
        state = state.copyWith(
          resumeError: friendlyErrorMessage(
            error,
            fallback: 'We couldn’t check your previous ride.',
          ),
        );
      }
    } finally {
      _resumeInFlight = false;
      if (!_disposed) state = state.copyWith(restoring: false);
    }
  }

  void setPickup(RideLocation location) => _changeRoute(pickup: location);

  void setDropoff(RideLocation location) => _changeRoute(dropoff: location);

  void _changeRoute({RideLocation? pickup, RideLocation? dropoff}) {
    if (state.stage != RideStage.setup && state.stage != RideStage.choosing)
      return;
    if (state.stage == RideStage.choosing && state.loading) return;
    _routeRevision++;
    _nearbyRevision++;
    state = state.copyWith(
      stage: RideStage.setup,
      pickup: pickup ?? state.pickup,
      dropoff: dropoff ?? state.dropoff,
      vehicleType: null,
      preferredDriverId: null,
      estimates: const {},
      loading: false,
      error: null,
      nearbyDrivers: const [],
      nearbyDriversLoading: false,
      nearbyDriversError: null,
    );
  }

  Future<void> fetchEstimates() async {
    final pickup = state.pickup;
    final dropoff = state.dropoff;
    if (pickup == null ||
        dropoff == null ||
        state.restoring ||
        state.resumeError != null ||
        state.loading ||
        state.stage != RideStage.setup)
      return;
    final revision = _routeRevision;
    state = state.copyWith(loading: true, error: null);
    try {
      final repo = ref.read(rideRepositoryProvider);
      final estimates = <String, RideEstimate>{};
      for (final type in rideVehicleTypes) {
        estimates[type] = await repo.estimate(
          vehicleType: type,
          pickup: pickup,
          dropoff: dropoff,
        );
      }
      if (_disposed || revision != _routeRevision) return;
      state = state.copyWith(
        stage: RideStage.choosing,
        estimates: estimates,
        vehicleType: estimates.keys.first,
        loading: false,
      );
      await loadNearbyDrivers();
    } catch (error) {
      if (_disposed || revision != _routeRevision) return;
      state = state.copyWith(
        loading: false,
        error: friendlyErrorMessage(
          error,
          fallback: 'Couldn’t get a fare estimate. Please try again.',
        ),
      );
    }
  }

  void editRoute() => _changeRoute();

  void previewDriver(String? id) {
    if (state.stage != RideStage.choosing || state.loading) return;
    if (id != null && !state.nearbyDrivers.any((driver) => driver.id == id))
      return;
    state = state.copyWith(preferredDriverId: id);
  }

  /// The drivers the rider can browse and pick from on the choosing screen's
  /// map and bottom list - refreshed whenever the pickup or vehicle type
  /// changes, not on a timer, since this is a one-time browse-and-pick list
  /// rather than a live-tracking view.
  Future<void> loadNearbyDrivers() async {
    final pickup = state.pickup;
    final vehicleType = state.vehicleType;
    if (pickup == null ||
        vehicleType == null ||
        state.stage != RideStage.choosing ||
        state.loading)
      return;
    final revision = ++_nearbyRevision;
    state = state.copyWith(
      nearbyDriversLoading: true,
      nearbyDriversError: null,
    );
    try {
      final drivers = await ref
          .read(rideRepositoryProvider)
          .nearbyDrivers(vehicleType: vehicleType, pickup: pickup);
      if (_disposed ||
          revision != _nearbyRevision ||
          state.stage != RideStage.choosing)
        return;
      state = state.copyWith(
        nearbyDrivers: drivers,
        nearbyDriversLoading: false,
        preferredDriverId: drivers.any((d) => d.id == state.preferredDriverId)
            ? state.preferredDriverId
            : null,
      );
    } catch (error) {
      if (_disposed ||
          revision != _nearbyRevision ||
          state.stage != RideStage.choosing)
        return;
      state = state.copyWith(
        preferredDriverId: null,
        nearbyDrivers: const [],
        nearbyDriversLoading: false,
        nearbyDriversError: friendlyErrorMessage(
          error,
          fallback: 'We couldn’t check for drivers near you.',
        ),
      );
    }
  }

  Future<void> requestRide({
    required String paymentMethod,
    String? phone,
  }) async {
    final pickup = state.pickup;
    final dropoff = state.dropoff;
    final vehicleType = state.vehicleType;
    if (pickup == null ||
        dropoff == null ||
        vehicleType == null ||
        state.estimates[vehicleType] == null ||
        state.stage != RideStage.choosing ||
        state.trip != null ||
        state.restoring ||
        state.resumeError != null ||
        state.loading)
      return;
    final preferredDriverId = state.preferredDriverId;
    state = state.copyWith(loading: true, error: null);
    try {
      final trip = await ref
          .read(rideRepositoryProvider)
          .createTrip(
            vehicleType: vehicleType,
            pickup: pickup,
            dropoff: dropoff,
            paymentMethod: paymentMethod,
            phone: phone,
            preferredDriverId: preferredDriverId,
          );
      if (!trip.isTerminal) await _activeRideStore.set(trip.id);
      if (_disposed) return;
      if (trip.isTerminal) {
        state = state.copyWith(
          stage: RideStage.live,
          trip: trip,
          loading: false,
        );
      } else {
        state = state.copyWith(
          stage: _stageForTrip(trip),
          trip: trip,
          loading: false,
        );
        _startPolling(trip.id);
      }
    } catch (error) {
      if (_disposed) return;
      if (error is ApiException && error.code == 'DRIVER_UNAVAILABLE') {
        state = state.copyWith(
          loading: false,
          preferredDriverId: null,
          error:
              'That driver is no longer available. Choose another or let Gabla find one.',
        );
        await loadNearbyDrivers();
        return;
      }
      final uncertain =
          error is! ApiException ||
          error.isTemporary ||
          error.statusCode == 409 ||
          error.statusCode == 401 ||
          error.statusCode == 403;
      state = state.copyWith(
        loading: false,
        error: uncertain
            ? null
            : friendlyErrorMessage(
                error,
                fallback: 'Couldn’t request this ride.',
              ),
        resumeError: uncertain
            ? 'We couldn’t confirm your request. Check your ride status before trying again.'
            : null,
      );
      _checkRecentOnResume = uncertain;
    }
  }

  RideStage _stageForTrip(RideTrip trip) =>
      trip.status == 'matched' && trip.riderConfirmedAt == null
      ? RideStage.confirming
      : RideStage.live;

  bool _isUncertainMutation(Object error) =>
      error is! ApiException || error.isTemporary || error.statusCode == 409;

  Future<void> confirm() async {
    final trip = state.trip;
    if (trip == null ||
        state.loading ||
        state.stage != RideStage.confirming ||
        state.trackingError != null)
      return;
    state = state.copyWith(loading: true, error: null);
    try {
      final updated = await ref
          .read(rideRepositoryProvider)
          .confirmTrip(trip.id);
      if (_disposed) return;
      state = state.copyWith(
        stage: _stageForTrip(updated),
        trip: updated,
        pickup: updated.pickup ?? state.pickup,
        dropoff: updated.dropoff ?? state.dropoff,
        loading: false,
      );
      if (updated.isTerminal) {
        _pollTimer?.cancel();
        await _activeRideStore.clear();
      } else {
        _startPolling(trip.id);
      }
    } catch (error) {
      if (_disposed) return;
      final uncertain = _isUncertainMutation(error);
      if (uncertain) _startPolling(trip.id);
      state = state.copyWith(
        loading: false,
        trackingError: uncertain
            ? 'Checking whether your confirmation went through.'
            : null,
        error: uncertain
            ? null
            : friendlyErrorMessage(
                error,
                fallback: 'Couldn’t confirm this ride.',
              ),
      );
    }
  }

  Future<void> cancel() async {
    final trip = state.trip;
    if (trip == null ||
        !trip.isCancellable ||
        state.loading ||
        state.trackingError != null)
      return;
    state = state.copyWith(loading: true, error: null);
    try {
      await ref.read(rideRepositoryProvider).cancelTrip(trip.id);
      _pollTimer?.cancel();
      await _activeRideStore.clear();
      if (_disposed) return;
      state = const RideFlowState();
    } catch (error) {
      if (_disposed) return;
      final uncertain = _isUncertainMutation(error);
      if (uncertain) _startPolling(trip.id);
      state = state.copyWith(
        loading: false,
        trackingError: uncertain
            ? 'Checking whether this ride was cancelled.'
            : null,
        error: uncertain
            ? null
            : friendlyErrorMessage(
                error,
                fallback: 'Couldn’t cancel this ride.',
              ),
      );
    }
  }

  /// Backs out of reviewing a match to the vehicle list, keeping the route
  /// and fare estimates so the rider doesn't have to redo the search - just
  /// cancels the pending match first so it doesn't linger server-side.
  Future<void> backToChoosing() async {
    final trip = state.trip;
    if (trip == null ||
        !trip.isCancellable ||
        state.loading ||
        state.trackingError != null)
      return;
    state = state.copyWith(loading: true, error: null);
    try {
      await ref.read(rideRepositoryProvider).cancelTrip(trip.id);
      _pollTimer?.cancel();
      await _activeRideStore.clear();
      if (_disposed) return;
      state = state.copyWith(
        stage: RideStage.choosing,
        trip: null,
        loading: false,
      );
    } catch (error) {
      if (_disposed) return;
      final uncertain = _isUncertainMutation(error);
      if (uncertain) _startPolling(trip.id);
      state = state.copyWith(
        loading: false,
        trackingError: uncertain
            ? 'Checking whether this ride was cancelled.'
            : null,
        error: uncertain
            ? null
            : friendlyErrorMessage(
                error,
                fallback: 'Couldn’t return to your fare.',
              ),
      );
    }
  }

  void _startPolling(String tripId) {
    _pollTimer?.cancel();
    var inFlight = false;
    _pollTimer = Timer.periodic(_pollInterval, (timer) async {
      if (inFlight || state.loading) return;
      inFlight = true;
      try {
        final trip = await ref.read(rideRepositoryProvider).fetchTrip(tripId);
        final stillRelevant =
            !_disposed &&
            !state.loading &&
            identical(_pollTimer, timer) &&
            state.trip?.id == tripId &&
            (state.stage == RideStage.live ||
                state.stage == RideStage.confirming);
        if (!stillRelevant) return;
        state = state.copyWith(
          trip: trip,
          stage: _stageForTrip(trip),
          trackingError: null,
        );
        if (trip.isTerminal) {
          _pollTimer?.cancel();
          await _activeRideStore.clear();
        }
      } catch (_) {
        if (!_disposed &&
            !state.loading &&
            identical(_pollTimer, timer) &&
            state.trip?.id == tripId &&
            (state.stage == RideStage.live ||
                state.stage == RideStage.confirming)) {
          state = state.copyWith(
            trackingError:
                'Showing the last update. We’ll refresh when we reconnect.',
          );
        }
      } finally {
        inFlight = false;
      }
    });
  }

  void reset() {
    _pollTimer?.cancel();
    state = const RideFlowState();
  }
}

final rideFlowControllerProvider =
    NotifierProvider<RideFlowController, RideFlowState>(RideFlowController.new);
