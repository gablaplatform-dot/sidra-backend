import '../../../core/network/api_exception.dart';
import '../../payments/payment_attempt.dart';
import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'bus_providers.dart';

class BusCheckoutState {
  const BusCheckoutState({
    this.phase = 'form',
    this.booking,
    this.error,
    this.restoring = true,
  });
  final String phase;
  final Map<String, dynamic>? booking;
  final String? error;
  final bool restoring;
}

/// A payment is never re-created when polling fails or a screen reopens.
/// Keep its ID in the waiting state, persist it and resume server lookup.
class BusCheckoutController extends FamilyNotifier<BusCheckoutState, String> {
  Timer? _timer;
  bool _polling = false, _alive = true;
  static const _uncertain = 'unconfirmed';
  String get _key => 'gabla.bus.pending.$arg';
  @override
  BusCheckoutState build(String arg) {
    _alive = true;
    ref.onDispose(() {
      _alive = false;
      _timer?.cancel();
    });
    Future.microtask(_restore);
    return const BusCheckoutState();
  }

  Future<void> _restore() async {
    try {
      final id = (await SharedPreferences.getInstance()).getString(_key);
      if (!_alive) return;
      if (id == null) {
        state = const BusCheckoutState(restoring: false);
        return;
      }
      if (id == _uncertain) {
        state = const BusCheckoutState(phase: _uncertain, restoring: false);
        return;
      }
      state = BusCheckoutState(
        phase: 'waiting',
        booking: {'id': id},
        restoring: false,
      );
      _startPolling();
      await refresh();
    } catch (_) {
      if (_alive)
        state = const BusCheckoutState(
          restoring: false,
          phase: 'restore_error',
          error:
              'Could not restore your payment. Retry before starting a new booking.',
        );
    }
  }

  Future<void> retryRestore() => _restore();
  Future<void> submit(Map<String, dynamic> body) async {
    if (state.restoring || state.phase != 'form') return;
    state = const BusCheckoutState(phase: 'submitting', restoring: false);
    var started = false;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!_alive) return;
      if (!await prefs.setString(_key, _uncertain)) {
        throw StateError('Booking status could not be saved.');
      }
      if (!_alive) {
        await prefs.remove(_key);
        return;
      }
      started = true;
      final b = await ref.read(busRepositoryProvider).createBooking(body);
      final id = b['bookingId']?.toString();
      if (id == null || id.isEmpty) {
        throw StateError('Booking did not return a payment reference.');
      }
      try {
        await prefs.setString(_key, id);
      } catch (_) {
        // The uncertainty marker prevents another attempt if recovery fails.
      }
      if (!_alive) return;
      state = BusCheckoutState(
        phase: 'waiting',
        booking: {...b, 'id': id},
        restoring: false,
      );
      if (_alive) {
        _startPolling();
        await refresh();
      }
    } catch (e) {
      if (started && isExplicitCheckoutRejection(e)) {
        try {
          final cleared = await (await SharedPreferences.getInstance()).remove(
            _key,
          );
          if (!cleared) throw StateError('Booking status could not be saved.');
          if (_alive)
            state = BusCheckoutState(
              phase: 'form',
              restoring: false,
              error: friendlyErrorMessage(e),
            );
        } catch (_) {
          if (_alive)
            state = const BusCheckoutState(phase: _uncertain, restoring: false);
        }
      } else if (_alive) {
        state = BusCheckoutState(
          phase: started ? _uncertain : 'restore_error',
          restoring: false,
          error: started
              ? null
              : 'Could not save your booking status. Retry before starting a new booking.',
        );
      }
    }
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => refresh());
  }

  Future<void> refresh() async {
    final id = state.booking?['id'];
    if (_polling || id == null || !_alive) return;
    _polling = true;
    try {
      final b = await ref.read(busRepositoryProvider).fetchBooking('$id');
      if (!_alive) return;
      final status = b['status'];
      final waiting = status == 'pending_payment' && b['expired'] != true;
      final canRestart =
          status == 'failed' || status == 'cancelled' || status == 'refunded';
      state = BusCheckoutState(
        phase: waiting
            ? 'waiting'
            : status == 'confirmed'
            ? 'confirmed'
            : canRestart
            ? 'failed'
            : 'review',
        booking: {...b, 'id': id},
        restoring: false,
      );
      if (!waiting) {
        _timer?.cancel();
        ref.invalidate(myTicketsProvider);
        ref.invalidate(tripDetailProvider(arg));
        if (status == 'confirmed') {
          try {
            await (await SharedPreferences.getInstance()).remove(_key);
          } catch (_) {}
        }
      }
    } catch (_) {
      if (_alive)
        state = BusCheckoutState(
          phase: 'waiting',
          booking: state.booking,
          restoring: false,
          error:
              'Connection interrupted. We are checking this payment; please do not pay again.',
        );
    } finally {
      _polling = false;
    }
  }

  Future<void> startAgain() async {
    if (state.phase != 'failed') return;
    _timer?.cancel();
    try {
      final cleared = await (await SharedPreferences.getInstance()).remove(
        _key,
      );
      if (!cleared) throw StateError('Booking status could not be cleared.');
      if (_alive) state = const BusCheckoutState(restoring: false);
    } catch (_) {
      if (_alive)
        state = BusCheckoutState(
          phase: 'failed',
          booking: state.booking,
          restoring: false,
          error: 'Could not clear the previous attempt. Please try again.',
        );
    }
  }
}

final busCheckoutProvider =
    NotifierProvider.family<BusCheckoutController, BusCheckoutState, String>(
      BusCheckoutController.new,
    );
