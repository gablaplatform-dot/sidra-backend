import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/api_exception.dart';
import 'package:gabla_mobile/core/widgets/async_value_view.dart';
import 'package:gabla_mobile/features/ride/application/active_ride_store.dart';
import 'package:gabla_mobile/features/ride/application/ride_flow_controller.dart';
import 'package:gabla_mobile/features/ride/application/ride_providers.dart';
import 'package:gabla_mobile/features/ride/data/ride_repository.dart';
import 'package:gabla_mobile/features/ride/domain/ride_trip.dart';
import 'package:shared_preferences/shared_preferences.dart';

DioException failure(
  DioExceptionType type, {
  String method = 'GET',
  String path = '/shops',
  int? status,
  Object? body,
}) {
  final request = RequestOptions(
    method: method,
    path: path,
    baseUrl: 'https://private.invalid',
  );
  return DioException(
    type: type,
    requestOptions: request,
    message: 'SocketException private.invalid MyBackendStackTrace',
    error: type == DioExceptionType.connectionError
        ? const SocketException('Failed host lookup private.invalid')
        : null,
    response: status == null
        ? null
        : Response(requestOptions: request, statusCode: status, data: body),
  );
}

ApiClient client(Dio dio) => ApiClient(
  getToken: () => null,
  onTokenRenewed: (_) {},
  onUnauthorized: () {},
  dio: dio,
);

class _RideRepository extends RideRepository {
  _RideRepository() : super(client(Dio()));
  var calls = 0;
  @override
  Future<RideTrip> fetchTrip(String tripId) async {
    expect(tripId, 'saved-ride');
    calls++;
    if (calls == 1) {
      throw ApiException.fromDio(failure(DioExceptionType.connectionError));
    }
    return const RideTrip(
      id: 'saved-ride',
      status: 'in_progress',
      vehicleType: 'car',
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('offline, timeout and service errors never show backend details', () {
    final offline = ApiException.fromDio(
      failure(DioExceptionType.connectionError),
    );
    expect(offline.failure, ApiFailure.offline);
    expect(offline.toString(), 'Check your internet connection.');
    expect(
      ApiException.fromDio(failure(DioExceptionType.receiveTimeout)).failure,
      ApiFailure.timeout,
    );
    final outage = ApiException.fromDio(
      failure(
        DioExceptionType.badResponse,
        status: 503,
        body: {
          'error': {'message': 'database failure private.invalid'},
        },
      ),
    );
    expect(outage.failure, ApiFailure.service);
    expect(outage.toString(), 'Gabla is having trouble right now.');
  });

  test('unknown response details and malformed envelopes stay private', () {
    for (final body in [
      {
        'error': ['backend HTML'],
      },
      {
        'error': {'code': 42, 'message': 'private.invalid'},
      },
      'Internal exception private.invalid',
    ]) {
      final logged = ApiException.fromDio(
        failure(DioExceptionType.badResponse, status: 400, body: body),
      );
      expect(
        logged.message,
        'Check the information you entered and try again.',
      );
      expect(logged.code, isNull);
    }
  });

  test(
    'known business failures retain useful copy and machine-readable code',
    () {
      final error = ApiException.fromDio(
        failure(
          DioExceptionType.badResponse,
          status: 409,
          body: {
            'error': {'code': 'INSUFFICIENT_COINS', 'message': 'private'},
          },
        ),
      );
      expect(error.code, 'INSUFFICIENT_COINS');
      expect(error.statusCode, 409);
      expect(error.message, contains('Top up your coin balance'));
      expect(
        friendlyErrorMessage(const UserFacingException('Turn on location.')),
        'Turn on location.',
      );
    },
  );

  test(
    'a timed out payment asks to check its status and is not retried',
    () async {
      var calls = 0;
      final dio = Dio()
        ..interceptors.add(
          InterceptorsWrapper(
            onRequest: (options, handler) {
              calls++;
              handler.reject(
                failure(
                  DioExceptionType.receiveTimeout,
                  method: options.method,
                  path: options.path,
                ),
              );
            },
          ),
        );
      await expectLater(
        client(dio).post<dynamic>('/payments/collect'),
        throwsA(
          isA<ApiException>().having(
            (error) => error.message,
            'message',
            contains('Check your payment status before trying again'),
          ),
        ),
      );
      expect(calls, 1);
    },
  );

  test('bus and event ticket checkout warn before paying again', () {
    for (final path in ['/bus/bookings', '/events/example/tickets/orders']) {
      final error = ApiException.fromDio(
        failure(DioExceptionType.receiveTimeout, method: 'POST', path: path),
      );
      expect(error.message, contains('Check your payment status'));
    }
  });

  test('document requests use the same recovery message', () async {
    final dio = Dio()
      ..interceptors.add(
        InterceptorsWrapper(
          onRequest: (_, handler) {
            handler.reject(failure(DioExceptionType.connectionError));
          },
        ),
      );
    await expectLater(
      client(dio).getPdf('/documents/test'),
      throwsA(
        isA<ApiException>().having(
          (error) => error.failure,
          'failure',
          ApiFailure.offline,
        ),
      ),
    );
  });

  testWidgets('offline recovery is inline with one explicit retry', (
    tester,
  ) async {
    var retries = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AsyncValueView<String>(
            value: AsyncError(
              ApiException.fromDio(failure(DioExceptionType.connectionError)),
              StackTrace.current,
            ),
            data: (_, value) => Text(value),
            onRetry: () => retries++,
          ),
        ),
      ),
    );
    expect(find.text('Connection lost'), findsOneWidget);
    expect(find.text('Check your internet connection.'), findsOneWidget);
    expect(find.textContaining('private.invalid'), findsNothing);
    expect(retries, 0);
    await tester.tap(find.text('Try again'));
    expect(retries, 1);
  });

  test('ride restore preserves the saved trip through an outage', () async {
    SharedPreferences.setMockInitialValues({
      'gabla_active_ride_trip': 'saved-ride',
    });
    final repo = _RideRepository();
    final container = ProviderContainer(
      overrides: [rideRepositoryProvider.overrideWithValue(repo)],
    );
    addTearDown(container.dispose);
    expect(container.read(rideFlowControllerProvider).restoring, isTrue);
    await Future<void>.delayed(Duration.zero);
    final failed = container.read(rideFlowControllerProvider);
    expect(failed.resumeError, 'Check your internet connection.');
    expect(await ActiveRideStore().get(), 'saved-ride');
    await container
        .read(rideFlowControllerProvider.notifier)
        .resumeActiveRide();
    final recovered = container.read(rideFlowControllerProvider);
    expect(recovered.stage, RideStage.live);
    expect(recovered.trip?.id, 'saved-ride');
    expect(recovered.resumeError, isNull);
  });
}
