import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_exception.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/venues/venue_data.dart';
import 'package:gabla_mobile/features/venues/venue_detail.dart';
import 'package:go_router/go_router.dart';

class _Session extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'test',
    user: AppUser(id: 'customer', name: 'Customer', email: ''),
  );
}

class _VenueApi extends ApiClient {
  _VenueApi()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );

  VenueJson? sent;
  final bookingPosts = <VenueJson>[];
  VenueJson? contactRequest;

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    if (path == '/venues/sites/site/contact') {
      return {'balance': 20, 'cost': 1} as T;
    }
    if (path == '/payments/coins') {
      return {'balance': 20} as T;
    }
    expect(path, '/venues/sites/site');
    expect(query?['startsAt'], isNotNull);
    return {
          'id': 'site',
          'name': 'Garden Pavilion',
          'info': 'A venue for receptions.',
          'address': 'Kololo, Kampala',
          'lat': .331,
          'lng': 32.599,
          'photos': [],
          'hasContact': true,
          'spaces': [
            {
              'id': 'garden',
              'name': 'Garden',
              'info': '',
              'capacity': 100,
              'amenities': ['Tables'],
              'photos': [],
              'opensMinute': 480,
              'closesMinute': 1320,
              'weekdays': [0, 1, 2, 3, 4, 5, 6],
              'available': true,
              'packages': [
                {
                  'id': 'plan',
                  'name': 'Reception package',
                  'info': '',
                  'baseUgx': 500000,
                  'updatedAt': '2026-12-13T01:00:00.000Z',
                  'extras': [
                    {
                      'id': 'food',
                      'label': 'Catering',
                      'priceUgx': 10000,
                      'perGuest': true,
                    },
                    {
                      'id': 'music',
                      'label': 'Music',
                      'priceUgx': 150000,
                      'perGuest': false,
                    },
                  ],
                },
              ],
            },
          ],
        }
        as T;
  }

  @override
  Future<T> post<T>(String path, {Object? body}) async {
    if (path == '/venues/sites/site/contact') {
      contactRequest = body as VenueJson;
      return {'phone': '+1 202-555-0142', 'spent': 1} as T;
    }
    expect(path, '/venues/spaces/garden/bookings');
    sent = body as VenueJson;
    bookingPosts.add(sent!);
    if (bookingPosts.length == 1) {
      throw const ApiException(
        message: 'Hidden internal error',
        failure: ApiFailure.timeout,
      );
    }
    return {'id': 'request'} as T;
  }
}

void main() {
  testWidgets(
    'venue package request removes extras and sends the revised quote',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 700));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _VenueApi();
      final start = DateTime.now().toUtc().add(const Duration(days: 2));
      final window = (
        startsAt: start,
        endsAt: start.add(const Duration(hours: 4)),
      );
      final router = GoRouter(
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) =>
                VenueDetailScreen(id: 'site', initialWindow: window),
          ),
          GoRoute(
            path: '$venueRoot/site/site/contact',
            builder: (_, _) => const VenueContactScreen(id: 'site'),
          ),
          GoRoute(
            path: '$venueRoot/bookings',
            builder: (_, _) => const Scaffold(body: Text('Booking history')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
            sessionControllerProvider.overrideWith(_Session.new),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Contact venue'));
      await tester.pumpAndSettle();
      expect(api.contactRequest, isNull);
      expect(find.text('+1 202-555-0142'), findsNothing);
      await tester.tap(find.text('Reveal number · 1 coin'));
      await tester.pumpAndSettle();
      expect(api.contactRequest, {'expectedCost': 1});
      expect(find.text('+1 202-555-0142'), findsOneWidget);
      expect(find.text('Call now'), findsOneWidget);
      router.pop();
      await tester.pumpAndSettle();

      await tester.tap(find.text('Info'));
      await tester.pumpAndSettle();
      expect(find.text('A venue for receptions.'), findsOneWidget);
      expect(find.text('Tables'), findsOneWidget);
      await tester.tap(find.text('Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('No venue photos yet.'), findsOneWidget);
      await tester.tap(find.text('Packages'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Reception package').hitTestable(),
        110,
      );
      await tester.pumpAndSettle();
      expect(find.text('Tables'), findsNothing);
      expect(find.textContaining('Catering'), findsNothing);
      await tester.tap(find.text('Reception package'));
      await tester.pumpAndSettle();

      expect(find.text('Request a venue'), findsOneWidget);
      final guestInput = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Number of guests',
      );
      await tester.scrollUntilVisible(
        guestInput.hitTestable(),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.enterText(guestInput, '30');
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Music').hitTestable(),
        110,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Music'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Send booking request'));
      await tester.pumpAndSettle();

      expect(api.bookingPosts, hasLength(1));
      expect(find.text('Request not confirmed'), findsOneWidget);
      expect(
        find.textContaining('Your details are still here'),
        findsOneWidget,
      );
      expect(find.text('Hidden internal error'), findsNothing);
      await tester.scrollUntilVisible(
        guestInput.hitTestable(),
        -100,
        scrollable: find.byType(Scrollable).first,
      );
      expect(tester.widget<TextField>(guestInput).controller?.text, '30');
      expect(find.text('Booking history'), findsNothing);

      // A deliberate retry keeps the same idempotency key and draft.
      await tester.tap(find.text('Send booking request'));
      await tester.pumpAndSettle();
      expect(api.bookingPosts, hasLength(2));
      expect(api.bookingPosts.last, api.bookingPosts.first);
      expect(api.sent?['extraIds'], ['food']);
      expect(api.sent?['expectedTotalUgx'], 800000);
      expect(api.sent?['startsAt'], start.toIso8601String());
      expect(find.text('Booking history'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
