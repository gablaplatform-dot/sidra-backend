import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/core/router/app_router.dart';
import 'package:gabla_mobile/core/theme/app_theme.dart';
import 'package:gabla_mobile/core/theme/app_theme_style.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/workspace/application/workspace_providers.dart';
import 'package:gabla_mobile/features/workspace/presentation/workspace_screen.dart';

class _ProviderSession extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'fixture-token',
    user: AppUser(
      id: 'owner',
      name: 'Business owner',
      email: 'owner@example.test',
      roles: ['provider'],
    ),
  );
}

class _FixtureApi extends ApiClient {
  _FixtureApi()
    : super(
        dio: Dio(),
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    const items = [
      {
        'id': 'rental-category',
        'name': 'Renting',
        'listingFields': [
          {
            'key': 'propertyType',
            'label': 'Property type',
            'options': ['House'],
            'required': true,
          },
        ],
      },
    ];
    final data = switch (path) {
      '/service-categories/mine' => {'items': items},
      '/listings/me' => {
        'items': [
          {
            'id': 'house',
            'name': 'House in Ntinda',
            'type': 'service',
            'serviceCategoryId': 'rental-category',
            'price': 500000,
          },
          {
            'id': 'old',
            'name': 'Old service',
            'type': 'service',
            'serviceCategoryId': 'other',
          },
        ],
        'total': 2,
      },
      '/providers/me' => {'id': 'business', 'categoryId': 'other'},
      _ => <String, dynamic>{},
    };
    return data as T;
  }
}

void main() {
  testWidgets(
    'provider profile shows only the grid and opens workspace pages',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.binding.setSurfaceSize(const Size(320, 740));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final dataLoads = <String>[];
      final identity = Completer<void>();
      final container = ProviderContainer(
        overrides: [
          sessionControllerProvider.overrideWith(_ProviderSession.new),
          apiClientProvider.overrideWithValue(_FixtureApi()),
          workspaceDataProvider.overrideWith((ref, path) async {
            dataLoads.add(path);
            if (path == '/providers/me') await identity.future;
            return <String, dynamic>{
              'id': 'business',
              'businessName': 'Fixture business',
              'media': <String, dynamic>{},
            };
          }),
        ],
      );
      addTearDown(container.dispose);
      await container.read(sessionControllerProvider.future);
      final router = container.read(appRouterProvider);
      router.go('/profile');
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(
            theme: AppTheme.resolve(AppThemeStyle.orbit, Brightness.light),
            routerConfig: router,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(1.6),
                disableAnimations: true,
              ),
              child: child!,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('My Products'), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('Fixture business'), findsNothing);
      identity.complete();
      await tester.pumpAndSettle();
      expect(find.text('Fixture business'), findsOneWidget);
      expect(find.byType(WorkspaceScreen), findsNothing);
      expect(dataLoads, ['/providers/me']);
      final left = tester.getTopLeft(find.text('My Products'));
      final right = tester.getTopLeft(find.text('My Services'));
      expect(left.dy, right.dy);
      expect(left.dx, lessThan(right.dx));

      await tester.tap(find.text('My Services'));
      await tester.pumpAndSettle();
      expect(find.text('Rentals'), findsOneWidget);
      expect(find.text('Add rental'), findsNothing);
      await tester.tap(find.text('Rentals'));
      await tester.pumpAndSettle();
      expect(find.text('House in Ntinda'), findsOneWidget);
      expect(find.text('Old service'), findsNothing);
      await tester.tap(find.widgetWithText(FloatingActionButton, 'Add rental'));
      await tester.pumpAndSettle();
      expect(find.text('Property type *'), findsOneWidget);
      expect(find.text('Listing name'), findsNothing);
      expect(find.text('Category / subcategory'), findsNothing);
      router.pop();
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();
      router.pop();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(find.text('Gallery'), 250);
      await tester.tap(find.text('Gallery'));
      await tester.pumpAndSettle();
      final gallery = tester.widget<WorkspaceScreen>(
        find.byType(WorkspaceScreen),
      );
      expect(gallery.section, 'gallery');
      expect(gallery.embedded, isFalse);
      expect(tester.takeException(), isNull);

      router.pop();
      await tester.pumpAndSettle();
      expect(find.byType(WorkspaceScreen), findsNothing);
      await tester.scrollUntilVisible(find.text('Account & settings'), 250);
      await tester.tap(find.text('Account & settings'));
      await tester.pumpAndSettle();
      expect(find.text('Your account'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Account details'), 220);
      expect(find.text('Account details'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 2));
    },
  );
}
