import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/api_exception.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/core/router/app_router.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/categories/domain/category.dart';
import 'package:gabla_mobile/features/search/application/search_providers.dart';
import 'package:gabla_mobile/features/search/presentation/search_results_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _offline = ApiException(
  message: 'Check your internet connection.',
  failure: ApiFailure.offline,
);

class _SignedOut extends SessionController {
  @override
  Future<Session?> build() async => null;
}

class _FixtureApi extends ApiClient {
  _FixtureApi()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async =>
      <String, dynamic>{} as T;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('search distinguishes a connection error from no results', (
    tester,
  ) async {
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchResultsProvider.overrideWith((ref, term) async {
            if (++attempts == 1) throw _offline;
            return const SearchResult();
          }),
        ],
        child: const MaterialApp(
          home: SearchResultsScreen(initialQuery: 'phones'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Connection lost'), findsOneWidget);
    expect(find.text('No results found'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('No results found'), findsOneWidget);
    expect(find.text('Connection lost'), findsNothing);
  });

  testWidgets('same-search refresh keeps matches during a network failure', (
    tester,
  ) async {
    final pending = Completer<SearchResult>();
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          searchResultsProvider.overrideWith((ref, term) async {
            attempts++;
            if (attempts == 1) {
              return SearchResult(
                categories: [
                  Category.fromJson({'id': 'p', 'name': 'Phones'}),
                ],
              );
            }
            if (attempts == 2) return pending.future;
            return const SearchResult();
          }),
        ],
        child: const MaterialApp(
          home: SearchResultsScreen(initialQuery: 'phones'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Phones'), findsOneWidget);
    await tester.tap(find.byTooltip('Search'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Phones'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    pending.completeError(_offline);
    await tester.pumpAndSettle();
    expect(find.text('Phones'), findsOneWidget);
    expect(find.text('Connection lost'), findsOneWidget);
    expect(find.text('No results found'), findsNothing);

    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Phones'), findsNothing);
    expect(find.text('No results found'), findsOneWidget);
    expect(attempts, 3);
  });

  testWidgets('unknown deep link states the issue and can recover to Home', (
    tester,
  ) async {
    final container = ProviderContainer(
      overrides: [
        sessionControllerProvider.overrideWith(_SignedOut.new),
        apiClientProvider.overrideWithValue(_FixtureApi()),
      ],
    );
    addTearDown(container.dispose);
    final router = container.read(appRouterProvider);
    router.go('/does-not-exist');
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('This link couldn’t open'), findsOneWidget);
    await tester.tap(find.text('Go to Home'));
    await tester.pump();
    expect(router.routeInformationProvider.value.uri.path, '/home');
    expect(tester.takeException(), isNull);
  });
}
