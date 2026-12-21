import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as gm;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';
import 'package:gabla_mobile/core/media/sound_video_screen.dart';
import 'package:gabla_mobile/core/location/map_mode.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/core/router/app_router.dart';
import 'package:gabla_mobile/core/theme/app_theme.dart';
import 'package:gabla_mobile/core/theme/app_theme_style.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/auth/presentation/login_screen.dart';
import 'package:gabla_mobile/features/auth/presentation/welcome_screen.dart';
import 'package:gabla_mobile/features/bus/presentation/bus_onboarding_screen.dart';
import 'package:gabla_mobile/features/bus/presentation/bus_operator_portal_screen.dart';
import 'package:gabla_mobile/features/bus/presentation/bus_route_editor.dart';
import 'package:gabla_mobile/features/categories/domain/category.dart';
import 'package:gabla_mobile/features/categories/presentation/category_detail_screen.dart';
import 'package:gabla_mobile/features/home/presentation/home_screen.dart';
import 'package:gabla_mobile/features/profile/presentation/profile_screen.dart';
import 'package:gabla_mobile/features/provider/presentation/listing_form_screen.dart';
import 'package:gabla_mobile/features/provider/application/provider_providers.dart';
import 'package:gabla_mobile/features/provider/presentation/provider_contact_panel.dart';
import 'package:gabla_mobile/features/payments/presentation/payment_sheet.dart';
import 'package:gabla_mobile/features/shop/presentation/shop_screen.dart';
import 'package:gabla_mobile/features/provider/presentation/provider_onboarding_screen.dart';
import 'package:gabla_mobile/features/search/application/search_providers.dart';
import 'package:gabla_mobile/features/search/presentation/search_results_screen.dart';
import 'package:gabla_mobile/features/guest_houses/domain/guest_house.dart';
import 'package:gabla_mobile/features/guest_houses/presentation/guest_house_booking_screen.dart';
import 'package:gabla_mobile/features/services/presentation/services_screen.dart';
import 'package:gabla_mobile/features/settings/application/theme_controller.dart';
import 'package:gabla_mobile/features/settings/domain/theme_preferences.dart';
import 'package:gabla_mobile/features/workspace/presentation/workspace_screen.dart';
import 'package:gabla_mobile/features/workspace/presentation/document_design_screen.dart';

class _Theme extends ThemeController {
  _Theme(this.style);
  final AppThemeStyle style;
  @override
  ThemePreferences build() => ThemePreferences.defaults.copyWith(style: style);
}

class _Session extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'fixture',
    user: AppUser(
      id: 'fixture',
      name: 'Grace',
      email: 'grace@example.test',
      roles: ['provider', 'user', 'bus_operator'],
    ),
  );
  void becomeCustomer() => state = const AsyncData(
    Session(
      accessToken: 'fixture',
      user: AppUser(
        id: 'fixture',
        name: 'Grace',
        email: 'grace@example.test',
        roles: ['user'],
      ),
    ),
  );
}

Map<String, dynamic> get _service => {
  'id': 'service',
  'name': 'A weekend by the lake',
  'type': 'service',
  'price': '50000',
  'providerId': 'business',
  'bookable': true,
  'bookingMode': 'request',
  'booking': {
    'unit': 'night',
    'inventory': 2,
    'capacity': 2,
    'advanceDays': 90,
    'minUnits': 1,
    'maxUnits': 5,
    'depositPercent': 30,
  },
};
Map<String, dynamic> get _business => {
  'id': 'business',
  'businessName': 'Lake House',
  'description': 'A quiet place for your next weekend.',
  'contact': {'phone': '0772123456'},
  'media': <String, dynamic>{},
  'location': <String, dynamic>{},
};

class FixtureApi extends ApiClient {
  FixtureApi()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );
  final requests = <String>[];
  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    requests.add(path);
    dynamic value;
    if (path == '/search') {
      value = {
        'categories': [
          {'id': 'directory', 'name': 'Accommodation'},
        ],
        'providers': [_business],
        'listings': [_service],
      };
    } else if (path == '/categories') {
      value = {
        'items': [
          {
            'id': 'directory',
            'name': 'Accommodation',
            'children': [
              {'id': 'child', 'name': 'Guest houses'},
            ],
          },
        ],
      };
    } else if (path == '/service-categories' || path == '/product-categories') {
      value = {
        'items': [
          {
            'id': 'category',
            'name': 'Guest houses',
            'effectiveListingFields': [
              {
                'key': 'rooms',
                'label': 'Rooms',
                'type': 'number',
                'required': true,
              },
            ],
          },
        ],
      };
    } else if (path == '/listings/me?limit=100') {
      value = {
        'items': [
          {..._service, 'status': 'approved'},
          {
            'id': 'mug',
            'name': 'Ceramic mug',
            'type': 'product',
            'price': 18000,
            'status': 'pending',
            'sku': 'MUG-24',
          },
        ],
      };
    } else if (path == '/listings' || path == '/listings/me') {
      value = {
        'items': [_service],
      };
    } else if (path.startsWith('/listings/')) {
      value = _service;
    } else if (path == '/providers/me') {
      value = _business;
    } else if (path == '/providers/districts') {
      value = {
        'items': ['Kampala', 'Jinja'],
      };
    } else if (path == '/providers') {
      value = {
        'items': [_business],
      };
    } else if (path == '/documents/settings') {
      value = {
        'settings': {
          'brand': {'businessName': 'Lake House', 'accentColor': '#123456'},
          'quotation': {
            'title': 'Quotation',
            'prefix': 'QT',
            'validityDays': 14,
          },
          'receipt': {'title': 'Receipt', 'prefix': 'RC'},
          'tax': {'enabled': false, 'percent': 18},
          'options': {'showQrCode': true},
          'payment': {'instructions': ''},
          'email': {'sendQuotation': true},
        },
      };
    } else if (path == '/guest-houses/host/bookings' ||
        path == '/guest-houses/bookings') {
      value = {
        'total': 1,
        'items': [
          {
            'id': 'reservation',
            'site': {'name': 'Lake House'},
            'startsAt': '2099-11-15T07:00:00Z',
            'endsAt': '2099-11-15T08:00:00Z',
            'status': 'pending',
            'totalUgx': 50000,
            'guestName': 'Amina',
            'guests': 2,
            'rooms': [
              {'name': 'Garden room'},
            ],
            'note': 'Please prepare a room with step-free access.',
          },
        ],
      };
    } else if (path == '/guest-houses/sites/service') {
      value = {
        'site': {
          'id': 'service',
          'name': 'Lake House',
          'address': 'Jinja',
          'lat': .44,
          'lng': 33.20,
          'rooms': [
            {
              'id': 'room',
              'name': 'Garden room',
              'roomType': 'Double',
              'capacity': 2,
              'dailyRate': 50000,
              'hourlyRate': 10000,
            },
          ],
        },
        'unlocked': true,
        'cost': 0,
        'balance': 10,
      };
    } else if (path.startsWith('/bus/onboarding')) {
      value = {
        'operator': {
          'companyName': 'Gabla Travel',
          'parkName': 'Kisenyi',
          'parkDistrict': 'Kampala',
        },
        'email': 'travel@example.test',
        'questions': <dynamic>[],
        'busTypes': <dynamic>[],
      };
    } else if (path == '/bus/operator/stats') {
      value = {
        'today': {'revenue': 0, 'tickets': 0},
        'month': <String, dynamic>{},
        'walletBalance': 0,
        'upcomingTrips': 0,
      };
    } else if (path == '/payments/wallet') {
      value = {'balance': '0'};
    } else if (path == '/payments/subscription') {
      value = {'status': 'inactive', 'enabled': false};
    } else {
      value = {'items': <dynamic>[]};
    }
    return value as T;
  }

  @override
  Future<T> post<T>(String path, {Object? body}) async =>
      <String, dynamic>{} as T;
}

class _Video extends VideoPlayerPlatform {
  late final StreamController<VideoEvent> events =
      StreamController<VideoEvent>.broadcast(
        onListen: () => scheduleMicrotask(
          () => events.add(
            VideoEvent(
              eventType: VideoEventType.initialized,
              duration: const Duration(seconds: 10),
              size: const Size(640, 480),
            ),
          ),
        ),
      );
  double volume = 0;
  int played = 0, disposed = 0;
  @override
  Future<void> init() async {}
  @override
  Future<int?> createWithOptions(VideoCreationOptions options) async => 42;
  @override
  Stream<VideoEvent> videoEventsFor(int playerId) => events.stream;
  @override
  Future<void> setLooping(int playerId, bool looping) async {}
  @override
  Future<void> setVolume(int playerId, double volume) async {
    this.volume = volume;
  }

  @override
  Future<void> play(int playerId) async {
    played++;
  }

  @override
  Future<void> pause(int playerId) async {}
  @override
  Future<void> dispose(int playerId) async {
    disposed++;
    await events.close();
  }

  @override
  Future<Duration> getPosition(int playerId) async => Duration.zero;
  @override
  Future<void> seekTo(int playerId, Duration position) async {}
  @override
  Future<void> setPlaybackSpeed(int playerId, double speed) async {}
  @override
  Widget buildViewWithOptions(VideoViewOptions options) => const SizedBox();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  setUpAll(() async {
    for (final e in {
      'Inter': 'Inter.ttf',
      'Manrope': 'Manrope.ttf',
      'DM Serif Display': 'DMSerifDisplay-Regular.ttf',
      'MaterialIcons': null,
    }.entries) {
      final font = FontLoader(e.key)
        ..addFont(
          rootBundle.load(
            e.value == null
                ? 'fonts/MaterialIcons-Regular.otf'
                : 'assets/fonts/${e.value}',
          ),
        );
      await font.load();
    }
  });
  test(
    'global search preserves all three result groups and nested directory categories',
    () async {
      final api = FixtureApi();
      final c = ProviderContainer(
        overrides: [apiClientProvider.overrideWithValue(api)],
      );
      addTearDown(c.dispose);
      final result = await c.read(searchResultsProvider('Lake').future);
      expect(result.providers.single.businessName, 'Lake House');
      expect(result.categories.single.id, 'directory');
      expect(result.listings.single.bookable, true);
      final category = Category.fromJson({
        'id': 'root',
        'children': [
          {'id': 'child', 'name': 'Guest houses'},
        ],
      });
      expect(category.children.single.name, 'Guest houses');
      expect(AppUser.fromJson({'id': 'user', 'role': 'provider'}).roles, [
        'provider',
      ]);
    },
  );
  test('guest house ranges count elapsed hours and days in Kampala', () {
    final start = DateTime.utc(2099, 11, 14, 22);
    final range = StayRange(start, start.add(const Duration(hours: 25)));
    expect(range.units(StayUnit.hour), 25);
    expect(range.units(StayUnit.day), 2);
    expect(stayTime(start), contains('15 Nov 2099 · 1:00 AM'));
    expect(
      range.overlaps(
        StayRange(range.end, range.end.add(const Duration(hours: 1))),
      ),
      isFalse,
    );
  });
  test('guest house room rejects overlapping or unsupported bookings', () {
    final room = StayRoom.fromJson({
      'id': 'room',
      'name': 'Garden room',
      'roomType': 'Double',
      'capacity': 2,
      'dailyRate': 50000,
      'booked': [
        {'startsAt': '2099-11-15T07:00:00Z', 'endsAt': '2099-11-15T08:00:00Z'},
      ],
    });
    final range = StayRange(
      DateTime.utc(2099, 11, 15, 7),
      DateTime.utc(2099, 11, 15, 8),
    );
    expect(room.canBook(range, StayUnit.day), isFalse);
    final free = StayRange(range.end, range.end.add(const Duration(hours: 24)));
    expect(room.canBook(free, StayUnit.hour), isFalse);
    expect(room.canBook(free, StayUnit.day), isTrue);
  });
  test(
    'bus draft payload preserves real ticket and recurring-day contracts',
    () {
      final route = emptyBusRoute()
        ..addAll({'originName': 'Kampala', 'destinationName': 'Gulu'});
      expect(validateBusRoute(route), isNull);
      final payload = busRoutePayload(route);
      expect((payload['departures'] as List).first['daysOfWeek'], [
        0,
        1,
        2,
        3,
        4,
        5,
        6,
      ]);
      expect(payload.containsKey('id'), false);
      route['destinationName'] = 'Kampala';
      expect(validateBusRoute(route), isNotNull);
    },
  );
  test('map mode defaults to satellite and persists the user choice', () async {
    final c = ProviderContainer();
    expect(c.read(mapModeProvider), gm.MapType.satellite);
    c.read(mapModeProvider.notifier).select(gm.MapType.hybrid);
    await Future<void>.delayed(Duration.zero);
    c.dispose();
    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    restored.read(mapModeProvider);
    await Future<void>.delayed(Duration.zero);
    expect(restored.read(mapModeProvider), gm.MapType.hybrid);
  });
  test(
    'authentication refresh keeps the router and pending destination alive',
    () async {
      final c = ProviderContainer(
        overrides: [sessionControllerProvider.overrideWith(_Session.new)],
      );
      addTearDown(c.dispose);
      await c.read(sessionControllerProvider.future);
      final before = c.read(appRouterProvider);
      before.go('/checkout?buy=service');
      (c.read(sessionControllerProvider.notifier) as _Session).becomeCustomer();
      await Future<void>.delayed(Duration.zero);
      expect(identical(before, c.read(appRouterProvider)), true);
      expect(
        before.routeInformationProvider.value.uri.queryParameters['buy'],
        'service',
      );
    },
  );
  testWidgets(
    'a tapped video opens with sound and releases the player when closed',
    (tester) async {
      final original = VideoPlayerPlatform.instance, video = _Video();
      VideoPlayerPlatform.instance = video;
      addTearDown(() => VideoPlayerPlatform.instance = original);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: FilledButton(
                onPressed: () =>
                    openSoundVideo(context, 'https://example.test/video.mp4'),
                child: const Text('Open video'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open video'));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(video.volume, 1);
      expect(video.played, greaterThan(0));
      await tester.tap(find.byTooltip('Mute'));
      await tester.pump();
      expect(video.volume, 0);
      await tester.tap(find.byTooltip('Enable sound'));
      await tester.pump();
      expect(video.volume, 1);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump();
      expect(find.byType(SoundVideoScreen), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();
      expect(video.disposed, 1);
    },
  );
  testWidgets(
    'guest house requests show arrival times, notes and approval controls',
    (tester) async {
      final api = FixtureApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sessionControllerProvider.overrideWith(_Session.new),
            apiClientProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(home: GuestHouseBookingsScreen(host: true)),
        ),
      );
      await tester.pumpAndSettle();
      expect(api.requests, contains('/guest-houses/host/bookings'));
      expect(find.textContaining('15 Nov 2099 · 10:00 AM'), findsOneWidget);
      expect(find.textContaining('step-free access'), findsOneWidget);
      await tester.ensureVisible(find.text('Approve'));
      await tester.tap(find.text('Approve'));
      await tester.pumpAndSettle();
      expect(find.text('Approve this stay?'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('provider listings switch between types, layouts, and filters', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          themeControllerProvider.overrideWith(
            () => _Theme(AppThemeStyle.gabla),
          ),
          sessionControllerProvider.overrideWith(_Session.new),
          apiClientProvider.overrideWithValue(FixtureApi()),
        ],
        child: const MaterialApp(home: WorkspaceScreen(section: 'listings')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ceramic mug'), findsOneWidget);
    expect(find.text('A weekend by the lake'), findsNothing);
    await tester.tap(find.byTooltip('List view'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'MUG-24');
    await tester.pumpAndSettle();
    expect(find.text('Ceramic mug'), findsOneWidget);
    await tester.tap(find.text('Filters'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('All statuses'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approved').last);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Apply filters'));
    await tester.tap(find.text('Apply filters'));
    await tester.pumpAndSettle();
    expect(find.text('No matching listings'), findsOneWidget);
    await tester.tap(find.text('Services (1)'));
    await tester.pumpAndSettle();
    expect(find.text('A weekend by the lake'), findsOneWidget);
    expect(find.text('Ceramic mug'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'the contact pass opens the existing payment sheet with the seller fee',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeControllerProvider.overrideWith(
              () => _Theme(AppThemeStyle.gabla),
            ),
            sessionControllerProvider.overrideWith(_Session.new),
            providerDetailProvider('business').overrideWith(
              (ref) async => {
                ..._business,
                'contactLocked': true,
                'contactFee': '2000',
              },
            ),
          ],
          child: const MaterialApp(
            home: Scaffold(body: ProviderContactPanel(providerId: 'business')),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unlock seller contact'), findsOneWidget);
      expect(find.text('0772123456'), findsNothing);
      await tester.tap(find.text('Continue to payment'));
      await tester.pumpAndSettle();
      final sheet = tester.widget<PaymentSheet>(find.byType(PaymentSheet));
      expect(sheet.endpoint, '/payments/contacts/unlock');
      expect(sheet.amount, 2000);
      expect(sheet.providerId, 'business');
    },
  );

  final pages = <String, Widget>{
    'home': const HomeScreen(),
    'shop': const ShopScreen(),
    'profile-listings': const WorkspaceScreen(section: 'listings'),
    'services': const ServicesScreen(),
    'search': const SearchResultsScreen(initialQuery: 'Lake'),
    'directory': const CategoryDetailScreen(categoryId: 'directory'),
    'profile': const ProfileScreen(),
    'bookings': const GuestHouseBookingsScreen(),
    'booking': const GuestHouseBookingScreen(siteId: 'service'),
    'listing-form': const ListingFormScreen(),
    'wallet': const WorkspaceScreen(section: 'wallet'),
    'documents': const WorkspaceScreen(section: 'documents'),
    'document-design': const DocumentDesignScreen(),
    'business': const WorkspaceScreen(section: 'business'),
    'analytics': const WorkspaceScreen(section: 'analytics'),
    'promotions': const WorkspaceScreen(section: 'ads'),
    'operator': const BusOperatorPortalScreen(),
    'operator-invitation': const BusOnboardingScreen(token: 'fixture-invite'),
    'provider-invitation': const ProviderOnboardingScreen(),
    'welcome': const WelcomeScreen(),
    'login': const LoginScreen(),
  };
  for (final style in AppThemeStyle.values) {
    for (final entry in pages.entries) {
      testWidgets('${style.name} ${entry.key} fits a narrow phone', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(320, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              themeControllerProvider.overrideWith(() => _Theme(style)),
              sessionControllerProvider.overrideWith(_Session.new),
              apiClientProvider.overrideWithValue(FixtureApi()),
            ],
            child: MaterialApp(
              theme: AppTheme.resolve(style, Brightness.light),
              home: MediaQuery(
                data: const MediaQueryData(
                  size: Size(320, 900),
                  textScaler: TextScaler.linear(1.2),
                  disableAnimations: true,
                ),
                child: entry.value,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final scrollable = find.byType(Scrollable);
        if (scrollable.evaluate().isNotEmpty) {
          await tester.drag(scrollable.first, const Offset(0, -650));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
        if (entry.key == 'bookings') {
          expect(find.text('Lake House'), findsOneWidget);
        } else if (entry.key == 'booking') {
          expect(find.text('Choose rooms'), findsOneWidget);
          expect(find.text('Garden room'), findsOneWidget);
        }
        expect(find.textContaining('coming soon'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
      });
    }
  }
}
