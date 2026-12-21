import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/coins/coin_wallet.dart';

class _Session extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'test-token',
    user: AppUser(id: 'viewer', name: 'Viewer', email: '', phone: '0700000000'),
  );
}

class _WalletApi extends ApiClient {
  _WalletApi({this.balance = 0, this.rate = 1000, this.previousStatus})
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );

  int balance;
  final int rate;
  final String? previousStatus;
  final attempts = <Map<String, Object?>>[];
  String latestStatus = 'pending';

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    if (path == '/payments/coins') {
      return {
            'balance': balance,
            'rateUgx': rate,
            'previewCost': 1,
            'topups': [
              if (attempts.isNotEmpty)
                {'coins': 10, 'amount': 10000, 'status': latestStatus},
              if (previousStatus != null)
                {'coins': 25, 'amount': 25000, 'status': previousStatus},
            ],
          }
          as T;
    }
    expect(path, '/payments/transactions/attempt-${attempts.length}/status');
    return {'status': latestStatus} as T;
  }

  @override
  Future<T> post<T>(String path, {Object? body}) async {
    expect(path, '/payments/coins/topups');
    final payload = Map<String, Object?>.from(body! as Map);
    expect(payload['coins'], 10);
    expect(payload['expectedRateUgx'], 1000);
    expect(payload['phone'], '0700000000');
    expect(payload['requestId'], isNotEmpty);
    latestStatus = 'pending';
    attempts.add(payload);
    return {'transactionId': 'attempt-${attempts.length}'} as T;
  }
}

final _topUp = find.ancestor(
  of: find.text('Top up with mobile money'),
  matching: find.byWidgetPredicate((widget) => widget is FilledButton),
);

Future<void> _openWallet(WidgetTester tester, _WalletApi api) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sessionControllerProvider.overrideWith(_Session.new),
        apiClientProvider.overrideWithValue(api),
      ],
      child: const MaterialApp(home: CoinWalletScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _startTopUp(WidgetTester tester) async {
  await tester.tap(_topUp);
  await tester.pumpAndSettle();
  await tester.tap(
    find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('10 coins'),
    ),
  );
  await tester.pumpAndSettle();
  final pay = find.text('Pay with mobile money');
  await tester.tap(pay);
  await tester.tap(pay); // Repeated taps cannot submit twice.
  await tester.pump();
  expect(find.text('Check your phone'), findsOneWidget);
}

void main() {
  for (final status in ['pending', 'review', 'failed']) {
    testWidgets('a $status attempt does not block another top-up', (
      tester,
    ) async {
      await _openWallet(tester, _WalletApi(balance: 0, previousStatus: status));
      expect(find.text('0 coins'), findsOneWidget);
      expect(tester.widget<FilledButton>(_topUp).onPressed, isNotNull);
      await tester.tap(_topUp);
      await tester.pumpAndSettle();
      expect(find.text('Top up coins'), findsOneWidget);
    });
  }

  testWidgets('top-up remains disabled when the server has no price', (
    tester,
  ) async {
    await _openWallet(tester, _WalletApi(balance: 7, rate: 0));
    expect(find.text('7 coins'), findsOneWidget);
    expect(tester.widget<FilledButton>(_topUp).onPressed, isNull);
  });

  testWidgets('closing an unpaid prompt allows a fresh idempotent attempt', (
    tester,
  ) async {
    // Older builds may still have a pending coin payment in secure storage.
    // Explicitly starting a new top-up must not restore that transaction.
    FlutterSecureStorage.setMockInitialValues({
      'gabla.payment.attempt.["viewer","/payments/coins/topups",null]':
          '["old-pending",null]',
    });
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final api = _WalletApi(balance: 0);
    await _openWallet(tester, api);
    await _startTopUp(tester);
    expect(api.attempts, hasLength(1));
    await tester.tap(find.text('Close · check again in your coin wallet'));
    await tester.pumpAndSettle();
    expect(find.text('0 coins'), findsOneWidget);
    expect(find.text('Pending'), findsOneWidget);

    await _startTopUp(tester);
    expect(api.attempts, hasLength(2));
    expect(api.attempts[1]['requestId'], isNot(api.attempts[0]['requestId']));
    api.latestStatus = 'succeeded';
    api.balance = 10;
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('0 coins'), findsNothing);
    expect(find.text('10 coins'), findsWidgets);
    expect(find.text('Confirmed'), findsOneWidget);
  });
}
