import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/education/education_browse.dart';
import 'package:gabla_mobile/features/education/education_data.dart';
import 'package:gabla_mobile/features/education/education_manage.dart';
import 'package:go_router/go_router.dart';

class _Session extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'test',
    user: AppUser(id: 'account', name: 'Account', email: ''),
  );
}

class _Api extends ApiClient {
  _Api()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );

  static const institution = <String, dynamic>{
    'id': 'school',
    'name': 'Sunrise Training College',
    'address': 'Ntinda, Kampala',
    'info': 'Practical vocational courses.',
    'type': 'college',
    'photos': <String>[],
    'hasContact': true,
    'courseCount': 1,
    'fromUgx': 250000,
    'courses': [
      {
        'id': 'course',
        'name': 'Solar panel installation',
        'description': 'Fit photovoltaic panels.',
        'costUgx': 250000,
        'duration': '12 weeks',
      },
    ],
  };

  Map<String, dynamic>? filters;
  EducationJson? contactRequest, savedInstitution, savedCourse;

  @override
  Future<List<dynamic>> getList(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    expect(path, '/education/manage');
    return savedInstitution == null ? [] : [institution];
  }

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    switch (path) {
      case '/education/institutions':
        filters = query;
        return {
              'items': [institution],
              'total': 1,
              'pageSize': 18,
            }
            as T;
      case '/education/institutions/school':
      case '/education/manage/school':
        return institution as T;
      case '/education/institutions/school/contact':
        return {'cost': 1, 'balance': 20} as T;
      case '/payments/coins':
        return {'balance': 20} as T;
      default:
        fail('Unexpected GET $path');
    }
  }

  @override
  Future<T> post<T>(String path, {Object? body}) async {
    switch (path) {
      case '/education/institutions/school/contact':
        contactRequest = body as EducationJson;
        return {'phone': null, 'email': 'college@example.test', 'spent': 1}
            as T;
      case '/education/manage':
        savedInstitution = body as EducationJson;
        return {'id': 'school'} as T;
      case '/education/manage/school/courses':
        savedCourse = body as EducationJson;
        return {'id': 'course'} as T;
      default:
        fail('Unexpected POST $path');
    }
  }
}

void main() {
  Future<void> open(
    WidgetTester tester,
    _Api api,
    String initialLocation,
  ) async {
    final router = GoRouter(
      initialLocation: initialLocation,
      routes: [
        GoRoute(
          path: educationRoot,
          builder: (_, _) => const EducationBrowseScreen(),
        ),
        GoRoute(
          path: '$educationRoot/institution/school',
          builder: (_, _) => const EducationDetailScreen(id: 'school'),
        ),
        GoRoute(
          path: '$educationRoot/institution/school/contact',
          builder: (_, _) => const EducationContactScreen(id: 'school'),
        ),
        GoRoute(
          path: educationManageRoot,
          builder: (_, _) => const EducationManageScreen(),
        ),
        GoRoute(
          path: '$educationManageRoot/school',
          builder: (_, _) => const EducationManageDetailScreen(id: 'school'),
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
  }

  Finder input(String label) => find.widgetWithText(TextFormField, label);

  testWidgets(
    'education search and filters lead to courses and paid contact confirmation',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(360, 730));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = _Api();
      await open(tester, api, educationRoot);
      await tester.enterText(find.byType(TextField), 'solar');
      await tester.pump(const Duration(milliseconds: 320));
      await tester.pumpAndSettle();
      expect(api.filters?['q'], 'solar');
      await tester.tap(find.byTooltip('Filter education'));
      await tester.pumpAndSettle();
      await tester.enterText(input('Location'), 'Ntinda');
      await tester.enterText(input('Maximum course cost (UGX)'), '250000');
      await tester.ensureVisible(find.text('Apply filters'));
      await tester.tap(find.text('Apply filters').hitTestable());
      await tester.pumpAndSettle();
      expect(api.filters?['location'], 'Ntinda');
      expect(api.filters?['maxCost'], 250000);
      await tester.tap(find.text('Sunrise Training College'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Solar panel installation'));
      await tester.pumpAndSettle();
      expect(find.text('Fit photovoltaic panels.'), findsOneWidget);
      await tester.tap(find.text('Gallery'));
      await tester.pumpAndSettle();
      expect(find.text('No photos yet.'), findsOneWidget);
      await tester.tap(find.text('Info'));
      await tester.pumpAndSettle();
      expect(find.text('Practical vocational courses.'), findsOneWidget);
      await tester.tap(find.text('Contact institution'));
      await tester.pumpAndSettle();
      expect(api.contactRequest, isNull);
      expect(find.text('college@example.test'), findsNothing);
      await tester.tap(find.text('Unlock contacts · 1 coin'));
      await tester.pumpAndSettle();
      expect(api.contactRequest, {'expectedCost': 1});
      expect(find.text('college@example.test'), findsOneWidget);
      expect(find.text('Send email'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'provider saves an institution and adds a free course without duration',
    (tester) async {
      final api = _Api();
      await open(tester, api, educationManageRoot);
      await tester.tap(find.text('Add institution'));
      await tester.pumpAndSettle();
      await tester.enterText(
        input('Institution name'),
        'Sunrise Training College',
      );
      await tester.enterText(
        input('About the institution'),
        'Practical vocational courses.',
      );
      await tester.ensureVisible(input('Area or street address'));
      await tester.enterText(
        input('Area or street address'),
        'Ntinda, Kampala',
      );
      await tester.tap(find.text('Save').hitTestable());
      await tester.pumpAndSettle();
      expect(api.savedInstitution?['address'], 'Ntinda, Kampala');
      await tester.tap(find.text('Add course'));
      await tester.pumpAndSettle();
      await tester.enterText(input('Course name'), 'Solar panel installation');
      await tester.enterText(
        input('Course description'),
        'Fit photovoltaic panels.',
      );
      await tester.enterText(input('Cost (UGX)'), '0');
      await tester.tap(find.text('Save').hitTestable());
      await tester.pumpAndSettle();
      expect(api.savedCourse?['costUgx'], 0);
      expect(api.savedCourse?['duration'], isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
