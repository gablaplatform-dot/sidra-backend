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
import 'package:gabla_mobile/features/professionals/professional_discovery.dart';
import 'package:gabla_mobile/features/professionals/professional_profile.dart';
import 'package:gabla_mobile/features/professionals/professional_manage.dart';

class _Session extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'test',
    user: AppUser(id: 'customer', name: 'Customer', email: ''),
  );
}

class _Api extends ApiClient {
  _Api()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );

  int reveals = 0;
  Map<String, dynamic> managedProfile = {
    'id': 'profile',
    'name': 'Amani Practice',
    'profession': 'Doctor',
    'location': 'Kampala',
    'photo': 'https://example.test/profile.webp',
    'bio': 'General medical care.',
    'phone': '+256 700 000 001',
    'showGallery': true,
    'gallery': [],
    'services': [],
  };
  int saves = 0;

  @override
  Future<T> put<T>(String path, {Object? body}) async {
    expect(path, '/professionals/manage/profile');
    final details = body as Map<String, dynamic>;
    expect(details['photo'], managedProfile['photo']);
    expect(details['phone'], managedProfile['phone']);
    managedProfile = {...managedProfile, ...details};
    saves++;
    return managedProfile as T;
  }

  final enhancedQueries = <String>[];
  final directoryQueries = <Map<String, dynamic>>[];

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    switch (path) {
      case '/professionals/manage':
        return [managedProfile] as T;
      case '/professionals/professions':
        return ['Doctor', 'Photographer'] as T;
      case '/professionals/profiles/profile/contact':
        return {'balance': 20 - reveals, 'cost': reveals == 0 ? 1 : 0} as T;
      case '/professionals/profiles/profile':
        return {
              'id': 'profile',
              'name': 'Amani Practice',
              'profession': 'Doctor',
              'location': 'Kampala',
              'photo': '',
              'bio': 'General medical care.',
              'gallery': [],
              'showGallery': true,
              'services': [],
            }
            as T;
      case '/professionals/directory':
        final request = query!;
        directoryQueries.add(Map.of(request));
        final page = request['page'] as int;
        final rotation = request['rotation'] as int;
        final doctor = (page + rotation).isOdd
            ? 'Amani Practice'
            : 'Kato Clinic';
        return {
              'items': [
                {
                  'id': doctor,
                  'name': doctor,
                  'profession': 'Doctor',
                  'location': 'Kampala',
                  'photo': '',
                },
              ],
              'more': page == 1,
            }
            as T;
      case '/professionals/search':
        final text = query?['q'] as String;
        if (query?['enhance'] == true) enhancedQueries.add(text);
        return {
              'order': ['categories', 'professionals', 'services'],
              'categories': [
                if (text == 'doctors')
                  {'key': 'doctor', 'name': 'Doctor', 'count': 1},
              ],
              'professionals': [],
              'services': [],
            }
            as T;
      default:
        throw StateError('Unexpected path $path');
    }
  }

  @override
  Future<T> post<T>(String path, {Object? body}) async {
    expect(path, '/professionals/profiles/profile/contact');
    final spent = reveals == 0 ? 1 : 0;
    expect(body, {'expectedCost': spent});
    reveals++;
    return {'spent': spent, 'phone': '+256 700 000 001'} as T;
  }
}

Widget _app(_Api api, Widget page, Brightness brightness) => ProviderScope(
  overrides: [
    apiClientProvider.overrideWithValue(api),
    sessionControllerProvider.overrideWith(_Session.new),
    coinWalletProvider.overrideWith(
      (ref) async => {'balance': 20 - api.reveals},
    ),
  ],
  child: MaterialApp(
    theme: AppTheme.resolve(AppThemeStyle.gabla, brightness),
    home: page,
  ),
);

void main() {
  testWidgets('discovery collapses its artwork and adds AI to typed results', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _Api();
    await tester.pumpWidget(
      _app(api, const ProfessionalsScreen(), Brightness.dark),
    );
    await tester.pumpAndSettle();
    expect(find.text('Find the right professional'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'doctors');
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text('Find the right professional'), findsNothing);
    expect(find.text('1 professional'), findsOneWidget);
    expect(api.enhancedQueries, isEmpty);
    await tester.pump(const Duration(milliseconds: 900));
    await tester.pumpAndSettle();
    expect(api.enhancedQueries, ['doctors']);
    expect(find.text('1 professional'), findsOneWidget);

    await tester.tap(find.text('Professions'));
    await tester.pumpAndSettle();
    expect(find.text('1 professional'), findsNothing);
    await tester.tap(find.text('Professions'));
    await tester.pumpAndSettle();
    expect(find.text('1 professional'), findsOneWidget);

    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Find the right professional'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'directory visits rotate the first result without reshuffling pages',
    (tester) async {
      final api = _Api();
      await tester.pumpWidget(
        _app(
          api,
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute(
                    builder: (_) => const ProfessionalDirectoryScreen(
                      profession: 'doctor',
                      title: 'Doctors',
                    ),
                  ),
                ),
                child: const Text('Open doctors'),
              ),
            ),
          ),
          Brightness.light,
        ),
      );

      await tester.tap(find.text('Open doctors'));
      await tester.pumpAndSettle();
      expect(find.text('Amani Practice'), findsOneWidget);
      final first = api.directoryQueries.single;
      expect(first['rotation'], 0);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Kato Clinic'), findsOneWidget);
      expect(api.directoryQueries.last, {...first, 'page': 2});

      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open doctors'));
      await tester.pumpAndSettle();
      expect(find.text('Kato Clinic'), findsOneWidget);
      expect(api.directoryQueries.last, {...first, 'rotation': 1});
    },
  );

  testWidgets(
    'contact screen waits for confirmation and then displays the number',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 650));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _Api();
      await tester.pumpWidget(
        _app(
          api,
          const ProfessionalContactScreen(id: 'profile'),
          Brightness.light,
        ),
      );
      await tester.pumpAndSettle();
      expect(api.reveals, 0);
      expect(find.text('+256 700 000 001'), findsNothing);
      await tester.tap(find.text('Reveal number · 1 coin'));
      await tester.pumpAndSettle();
      expect(api.reveals, 1);
      expect(find.text('1 coin used'), findsOneWidget);
      expect(find.text('+256 700 000 001'), findsOneWidget);
      expect(find.text('Call now'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('provider can select a custom profession and save the profile', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final api = _Api();
    await tester.pumpWidget(
      _app(
        api,
        const ManageProfessionalScreen(id: 'profile'),
        Brightness.light,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Edit profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Doctor'));
    await tester.pumpAndSettle();
    expect(find.text('Photographer'), findsOneWidget);
    await tester.enterText(
      find.byType(TextField).last,
      'Occupational Therapist',
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use “Occupational Therapist”'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Save changes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(api.saves, 1);
    expect(api.managedProfile['profession'], 'Occupational Therapist');
    expect(find.text('Occupational Therapist · Published'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
