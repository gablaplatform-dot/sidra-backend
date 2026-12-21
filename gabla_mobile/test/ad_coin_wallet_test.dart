import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/coins/ad_reward_option.dart';
import 'package:gabla_mobile/features/coins/coin_wallet.dart';

class _Session extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'test',
    user: AppUser(id: 'user', name: 'User', email: ''),
  );
}

class _Wallet extends ApiClient {
  _Wallet()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );
  bool credited = false;
  int reservations = 0;
  int walletReads = 0;
  int statusReads = 0;

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    if (path == '/payments/coins/ad-rewards/opaque-test-token') {
      statusReads++;
      credited = true;
      return <String, dynamic>{'status': 'credited', 'coins': 1} as T;
    }
    if (path != '/payments/coins') throw StateError(path);
    walletReads++;
    return <String, dynamic>{
          'balance': credited ? 1 : 0,
          'rateUgx': 100,
          'previewCost': 1,
          'topups': <Object>[],
        }
        as T;
  }

  @override
  Future<T> post<T>(String path, {Object? body}) async {
    expect(path, '/payments/coins/ad-rewards');
    reservations++;
    return <String, dynamic>{'intent': 'opaque-test-token', 'coins': 1} as T;
  }
}

const _channel = MethodChannel('gabla/rewarded_coins');

Future<void> _showWallet(
  WidgetTester tester,
  _Wallet api, {
  bool test = false,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiClientProvider.overrideWithValue(api),
        sessionControllerProvider.overrideWith(_Session.new),
        adCoinOfferProvider.overrideWith(
          (ref) async => AdCoinOffer('test-unit', test: test),
        ),
      ],
      child: const MaterialApp(home: CoinWalletScreen()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() => messenger.setMockMethodCallHandler(_channel, null));

  testWidgets('sample ad does not reserve or credit coins', (tester) async {
    final api = _Wallet();
    final methods = <String>[];
    messenger.setMockMethodCallHandler(_channel, (call) async {
      methods.add(call.method);
      return call.method == 'show' ? 'earned' : null;
    });
    await _showWallet(tester, api, test: true);
    expect(find.text('Top up with mobile money'), findsOneWidget);
    expect(find.text('0 coins'), findsOneWidget);
    await tester.tap(find.text('Watch a test ad'));
    await tester.pumpAndSettle();
    expect(
      find.text('Test ad completed. No coins were added.'),
      findsOneWidget,
    );
    expect(methods, ['prepare', 'show', 'discard']);
    expect(api.reservations, 0);
    expect(api.statusReads, 0);
    expect(find.text('0 coins'), findsOneWidget);
  });

  testWidgets(
    'live award waits for verified status then refreshes the balance',
    (tester) async {
      final api = _Wallet();
      messenger.setMockMethodCallHandler(_channel, (call) async {
        if (call.method == 'show') {
          expect(api.reservations, 1);
          expect(call.arguments['intent'], 'opaque-test-token');
          expect(api.credited, isFalse);
          return 'earned';
        }
        return null;
      });
      await _showWallet(tester, api);
      await tester.tap(find.text('Watch an ad · earn 1 coin'));
      await tester.pumpAndSettle();
      expect(find.text('1 coins'), findsOneWidget);
      expect(api.statusReads, 1);
      expect(api.walletReads, 2);
    },
  );

  testWidgets('dismissal permits reuse without credit or losing mobile money', (
    tester,
  ) async {
    final api = _Wallet();
    messenger.setMockMethodCallHandler(
      _channel,
      (call) async => call.method == 'show' ? 'dismissed' : null,
    );
    await _showWallet(tester, api);
    await tester.tap(find.text('Watch an ad · earn 1 coin'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ad closed.'), findsOneWidget);
    expect(find.text('Top up with mobile money'), findsOneWidget);
    expect(find.text('0 coins'), findsOneWidget);
    expect(api.statusReads, 0);
    expect(
      tester
          .widget<OutlinedButton>(
            find.widgetWithText(OutlinedButton, 'Watch an ad · earn 1 coin'),
          )
          .onPressed,
      isNotNull,
    );
  });
}
