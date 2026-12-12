import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/core/theme/app_theme.dart';
import 'package:gabla_mobile/core/theme/app_theme_style.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/coins/coin_wallet.dart';
import 'package:gabla_mobile/features/guest_houses/domain/guest_house.dart';
import 'package:gabla_mobile/features/guest_houses/presentation/guest_house_browse_screen.dart';

class _Session extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'test',
    user: AppUser(id: 'guest', name: 'Guest', email: ''),
  );
}

class _Api extends ApiClient {
  _Api()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );
  int opens = 0;

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/guest-houses/sites/site');
    return {
          'site': {
            'id': 'site',
            'name': 'Garden Court',
            'address': 'Ntinda, Kampala',
            'lat': .35,
            'lng': 32.61,
            'dailyFrom': 90000,
            if (opens > 0) 'rules': 'Quiet after 10 pm',
            if (opens > 0)
              'rooms': [
                {
                  'id': 'room',
                  'name': 'Garden double',
                  'roomType': 'Double',
                  'capacity': 2,
                  'amenities': ['Wi-Fi'],
                  'dailyRate': 90000,
                },
              ],
          },
          'cost': opens == 0 ? 1 : 0,
          'balance': opens == 0 ? 20 : 19,
          'unlocked': opens > 0,
        }
        as T;
  }

  @override
  Future<T> post<T>(String path, {Object? body}) async {
    expect(path, '/guest-houses/sites/site/open');
    expect(body, {'expectedCost': 1});
    opens++;
    return {'spent': 1} as T;
  }
}

void main() {
  testWidgets('guest house details unlock with coins and fit a narrow phone', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _Api();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_Session.new),
          apiClientProvider.overrideWithValue(api),
          coinWalletProvider.overrideWith(
            (ref) async => {'balance': 20 - api.opens},
          ),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(AppThemeStyle.gabla, Brightness.light),
          home: const GuestHouseDetailScreen(siteId: 'site'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Open guest house · 1 coin'), findsOneWidget);
    expect(find.text('Garden double'), findsNothing);
    await tester.tap(find.text('Open guest house · 1 coin'));
    await tester.pumpAndSettle();
    expect(find.text('Choose dates and rooms'), findsOneWidget);
    expect(find.text('−1 coin'), findsOneWidget);
    expect(api.opens, 1);
    await tester.drag(find.byType(ListView), const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(find.text('Garden double'), findsOneWidget);
    expect(find.text('Wi-Fi'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('−1 coin'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('room availability keeps exact booking boundaries', () {
    final start = DateTime.utc(2030, 2, 1, 9);
    final end = start.add(const Duration(hours: 2));
    final room = StayRoom.fromJson({
      'id': 'r',
      'name': 'Twin room',
      'roomType': 'Twin',
      'capacity': 2,
      'hourlyRate': 10000,
      'dailyRate': 80000,
      'booked': [
        {'startsAt': start.toIso8601String(), 'endsAt': end.toIso8601String()},
      ],
    });
    final adjacent = StayRange(end, end.add(const Duration(minutes: 90)));
    expect(room.canBook(adjacent, StayUnit.hour), isTrue);
    expect(adjacent.units(StayUnit.hour), 2);
    expect(room.canBook(StayRange(start, end), StayUnit.hour), isFalse);
    expect(adjacent.units(StayUnit.day), 1);
  });
}
