import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/api_exception.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/features/community/presentation/event_ticket_screens.dart';
import 'package:gabla_mobile/features/workspace/presentation/workspace_form.dart';
import 'package:go_router/go_router.dart';

const offline = ApiException(
  message: 'Check your internet connection.',
  failure: ApiFailure.offline,
);

class _TicketApi extends ApiClient {
  _TicketApi()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );
  final attempts = <(String, Object?)>[];
  Completer<Map<String, dynamic>> response = Completer();

  @override
  Future<T> post<T>(String path, {Object? body}) async {
    attempts.add((path, body));
    return await response.future as T;
  }

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async =>
      ({'title': 'Garden', 'canManage': true}) as T;
}

void main() {
  testWidgets('verify failure is not an invalid pass; retry is guarded', (
    tester,
  ) async {
    final api = _TicketApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: const MaterialApp(home: EventDoorScreen(id: 'garden')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'ge-42');
    await tester.pump();
    final verify = find.text('Verify and check in');
    final submit = tester
        .widget<FilledButton>(
          find.ancestor(of: verify, matching: find.byType(FilledButton)),
        )
        .onPressed!;
    submit();
    submit();
    await tester.pump();
    expect(api.attempts.length, 1);
    expect(api.attempts.single.$1, '/events/garden/tickets/redeem');
    expect(api.attempts.single.$2, {'number': 'GE-42'});
    api.response.completeError(offline);
    await tester.pumpAndSettle();
    expect(find.text('Couldn’t verify this ticket'), findsOneWidget);
    expect(find.text('Not found'), findsNothing);
    api.response = Completer();
    await tester.ensureVisible(find.text('Check again'));
    await tester.tap(find.text('Check again'));
    await tester.pump();
    api.response.complete({'status': 'valid'});
    await tester.pumpAndSettle();
    expect(api.attempts.length, 2);
    expect(find.text('Checked in. Admit this guest.'), findsOneWidget);
    expect(
      tester
          .widget<FilledButton>(
            find.ancestor(of: verify, matching: find.byType(FilledButton)),
          )
          .onPressed,
      isNull,
    );
    await tester.enterText(find.byType(TextField), 'ge-missing');
    await tester.pump();
    api.response = Completer();
    await tester.tap(verify);
    await tester.pump();
    api.response.complete({'status': 'not_found'});
    await tester.pumpAndSettle();
    expect(find.text('Not found'), findsOneWidget);
  });

  testWidgets('uncertain checkout keeps details and never resends the prompt', (
    tester,
  ) async {
    final api = _TicketApi();
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) =>
              const EventTicketCheckout(eventId: 'garden', price: 500),
        ),
        GoRoute(
          path: '/events/tickets',
          builder: (_, _) => const Scaffold(body: Text('Ticket history')),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiClientProvider.overrideWithValue(api)],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), 'guest@example.com');
    await tester.enterText(fields.at(1), '0772123456');
    await tester.tap(find.text('Pay UGX 500'));
    await tester.pump();
    api.response.completeError(offline);
    await tester.pumpAndSettle();
    expect(find.text('Payment request not confirmed'), findsOneWidget);
    expect(find.text('guest@example.com'), findsOneWidget);
    expect(find.text('0772123456'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(api.attempts.length, 1);
    await tester.ensureVisible(find.text('My event tickets'));
    await tester.tap(find.text('My event tickets'));
    await tester.pumpAndSettle();
    expect(find.text('Ticket history'), findsOneWidget);
  });

  testWidgets('workspace save keeps a failed draft and supports retry', (
    tester,
  ) async {
    final result = Completer<void>();
    var saves = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showWorkspaceForm(
                context,
                title: 'New collection',
                fields: const [WorkspaceField('name', 'Name')],
                save: (values) async {
                  expect(values['name'], 'Garden goods');
                  if (++saves == 1) await result.future;
                },
              ),
              child: const Text('Open form'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open form'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField), 'Garden goods');
    await tester.tap(find.text('Save'));
    await tester.pump();
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.close_rounded),
          )
          .onPressed,
      isNull,
    );
    result.completeError(offline);
    await tester.pumpAndSettle();
    expect(find.text('Changes not saved'), findsOneWidget);
    expect(find.text('Garden goods'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(saves, 2);
    expect(find.text('New collection'), findsNothing);
  });
}
