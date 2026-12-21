import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/api_exception.dart';
import 'package:gabla_mobile/features/bus/application/bus_checkout_controller.dart';
import 'package:gabla_mobile/features/bus/application/bus_providers.dart';
import 'package:gabla_mobile/features/bus/data/bus_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'unknown booking response does not place another booking after reopen',
    () async {
      final fake = _BookingRepository()..response = {};
      ProviderContainer open() => ProviderContainer(
        overrides: [busRepositoryProvider.overrideWithValue(fake)],
      );
      final first = open();
      final provider = busCheckoutProvider('trip');
      final checkout = first.read(provider.notifier);
      await Future<void>.delayed(Duration.zero);
      await checkout.submit({'tripId': 'trip'});
      expect(first.read(provider).phase, 'unconfirmed');
      first.dispose();
      final second = open();
      addTearDown(second.dispose);
      final restored = second.read(provider.notifier);
      await Future<void>.delayed(Duration.zero);
      expect(second.read(provider).phase, 'unconfirmed');
      await restored.submit({'tripId': 'trip'});
      expect(fake.submitCount, 1);
      expect(fake.fetchCount, 0);
    },
  );

  test(
    'explicit booking refusal goes back to the unchanged booking form',
    () async {
      final fake = _BookingRepository()
        ..error = const ApiException(
          message: 'Check your number.',
          statusCode: 422,
        );
      final scope = ProviderContainer(
        overrides: [busRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(scope.dispose);
      final provider = busCheckoutProvider('trip');
      final checkout = scope.read(provider.notifier);
      await Future<void>.delayed(Duration.zero);
      await checkout.submit({'tripId': 'trip'});
      expect(scope.read(provider).phase, 'form');
      expect(scope.read(provider).error, 'Check your number.');
      expect(
        (await SharedPreferences.getInstance()).getString(
          'gabla.bus.pending.trip',
        ),
        isNull,
      );
    },
  );

  test(
    'expired booking still checks the same reference without placing another',
    () async {
      final fake = _BookingRepository();
      final scope = ProviderContainer(
        overrides: [busRepositoryProvider.overrideWithValue(fake)],
      );
      addTearDown(scope.dispose);
      final provider = busCheckoutProvider('trip');
      final checkout = scope.read(provider.notifier);
      await Future<void>.delayed(Duration.zero);
      await checkout.submit({'tripId': 'trip'});
      expect(scope.read(provider).phase, 'review');
      fake.status = {'status': 'confirmed'};
      await checkout.refresh();
      expect(scope.read(provider).phase, 'confirmed');
      expect(fake.fetchCount, 2);
      expect(fake.submitCount, 1);
    },
  );
}

class _BookingRepository extends BusRepository {
  _BookingRepository()
    : super(
        ApiClient(
          getToken: () => null,
          onTokenRenewed: (_) {},
          onUnauthorized: () {},
        ),
      );

  Map<String, dynamic> response = {'bookingId': 'booking'};
  Map<String, dynamic> status = {'status': 'pending_payment', 'expired': true};
  ApiException? error;
  int submitCount = 0, fetchCount = 0;

  @override
  Future<Map<String, dynamic>> createBooking(Map<String, dynamic> body) async {
    submitCount++;
    if (error != null) throw error!;
    return response;
  }

  @override
  Future<Map<String, dynamic>> fetchBooking(String id) async {
    expect(id, 'booking');
    fetchCount++;
    return status;
  }
}
