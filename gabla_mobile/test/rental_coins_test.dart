import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/network/api_client.dart';
import 'package:gabla_mobile/core/network/network_providers.dart';
import 'package:gabla_mobile/features/auth/application/session_controller.dart';
import 'package:gabla_mobile/features/auth/domain/session.dart';
import 'package:gabla_mobile/features/coins/rental_preview_gate.dart';
import 'package:gabla_mobile/features/shop/presentation/listing_detail_shimmer.dart';

class _Session extends SessionController {
  @override
  Future<Session?> build() async => const Session(
    accessToken: 'test-token',
    user: AppUser(id: 'viewer', name: 'Viewer', email: ''),
  );
}

class _Api extends ApiClient {
  _Api()
    : super(
        getToken: () => null,
        onTokenRenewed: (_) {},
        onUnauthorized: () {},
      );

  var posts = 0;

  @override
  Future<T> get<T>(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/payments/coins/rentals/rental');
    return {
          'cost': posts == 0 ? 1 : 0,
          'balance': 20 - posts,
          'unlocked': posts > 0,
        }
        as T;
  }

  @override
  Future<T> post<T>(String path, {Object? body}) async {
    expect(path, '/payments/coins/rentals/rental');
    expect(body, {'expectedCost': 1});
    posts++;
    return {'balance': 19, 'spent': 1} as T;
  }
}

void main() {
  testWidgets('confirmed debit shimmers until the rental details arrive', (
    tester,
  ) async {
    final api = _Api();
    final detailsLoading = ValueNotifier(false);
    addTearDown(detailsLoading.dispose);
    Widget page(Key key) => MaterialApp(
      key: key,
      home: ValueListenableBuilder(
        valueListenable: detailsLoading,
        builder: (_, loading, _) => RentalPreviewGate(
          listingId: 'rental',
          name: 'Garden house',
          detailsLoading: loading,
          onOpened: () => detailsLoading.value = true,
          builder: (feedback) => Scaffold(
            appBar: AppBar(actions: [feedback]),
            body: const Text('Full details'),
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_Session.new),
          apiClientProvider.overrideWithValue(api),
        ],
        child: page(const ValueKey('first')),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.posts, 0);
    expect(find.text('Full details'), findsNothing);
    await tester.tap(find.text('Open listing · 1 coin'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(api.posts, 1);
    expect(find.byType(ListingDetailShimmer), findsOneWidget);
    expect(find.text('Full details'), findsNothing);
    expect(find.text('−1 coin'), findsOneWidget);

    detailsLoading.value = false;
    await tester.pumpAndSettle();
    expect(find.byType(ListingDetailShimmer), findsNothing);
    expect(find.text('Full details'), findsOneWidget);
    expect(find.text('−1 coin'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('−1 coin'), findsNothing);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          sessionControllerProvider.overrideWith(_Session.new),
          apiClientProvider.overrideWithValue(api),
        ],
        child: page(const ValueKey('reopened')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Full details'), findsOneWidget);
    expect(find.text('−1 coin'), findsNothing);
    expect(api.posts, 1);
  });
}
