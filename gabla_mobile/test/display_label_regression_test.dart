import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gabla_mobile/core/utils/display_labels.dart';
import 'package:gabla_mobile/features/orders/domain/order.dart';
import 'package:gabla_mobile/features/provider/application/provider_providers.dart';
import 'package:gabla_mobile/features/ride/domain/nearby_driver.dart';
import 'package:gabla_mobile/features/shop/application/commerce_providers.dart';
import 'package:gabla_mobile/features/shop/application/shop_providers.dart';
import 'package:gabla_mobile/features/shop/domain/product.dart';
import 'package:gabla_mobile/features/shop/presentation/commerce_widgets.dart';
import 'package:gabla_mobile/features/shop/presentation/product_detail_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _shopId = 'cm123456789abcdefghijklmn';
const _uuid = 'b7b40546-2d7a-43b5-ba72-29541474b5d9';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'display names suppress identifiers without rejecting concrete brands',
    () {
      expect(entityDisplayName(_shopId), isNull);
      expect(entityDisplayName(_uuid), isNull);
      expect(entityDisplayName('seller-1', ids: ['seller-1']), isNull);
      expect(entityDisplayName('  Studio 54  '), 'Studio 54');
      expect(entityDisplayName('3M'), '3M');
      expect(enumDisplayLabel('contact_unlock'), 'Contact unlock');
      expect(enumDisplayLabel(_uuid), isNull);
    },
  );

  test('data models retain route identifiers and confirmed seller names', () {
    final listing = Product.fromJson({
      'id': 'a',
      'name': 'A canvas bag',
      'price': 20000,
      'provider': {'id': _shopId, 'businessName': _shopId},
    });
    expect(listing.providerId, _shopId);
    expect(listing.providerName, isNull);
    final order = Order.fromJson({
      'id': 'order-012345',
      'providerId': _shopId,
      'providerName': ' Kampala Makers ',
      'provider': {'id': _shopId, 'businessName': _shopId},
    });
    expect(order.providerId, _shopId);
    expect(order.providerName, 'Kampala Makers');
    expect(order.reference, '#012345');
    final driver = NearbyDriver.fromJson({
      'id': _uuid,
      'name': _uuid,
      'lat': 0.3476,
      'lng': 32.5825,
      'licensePlate': 'UBA 123A',
    });
    expect(driver.id, _uuid);
    expect(driver.name, isNull);
    expect(driver.licensePlate, 'UBA 123A');
  });

  testWidgets(
    'Shop detail shows fallback then the shop name and retains the destination',
    (tester) async {
      final provider = Completer<Map<String, dynamic>>();
      final router = GoRouter(
        initialLocation: '/shop/product/a',
        routes: [
          GoRoute(
            path: '/shop/product/:id',
            builder: (_, state) =>
                ProductDetailScreen(listingId: state.pathParameters['id']!),
          ),
          GoRoute(
            path: '/provider/:id',
            builder: (_, state) => Scaffold(
              body: Text('Shop opened: ${state.pathParameters['id']}'),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            productDetailProvider('a').overrideWith(
              (ref) async => const Product(
                id: 'a',
                name: 'Canvas bag',
                price: 20000,
                providerId: _shopId,
                providerName: _shopId,
              ),
            ),
            providerDetailProvider.overrideWith((ref, id) {
              expect(id, _shopId);
              return provider.future;
            }),
            similarProductsProvider('a').overrideWith((ref) async => []),
            sellerProductsProvider(_shopId).overrideWith((ref) async => []),
            productTreeProvider.overrideWith((ref) async => []),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.scrollUntilVisible(
        find.text('Shop details unavailable'),
        250,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(_shopId), findsNothing);
      provider.complete({'id': _shopId, 'businessName': 'Kampala Makers'});
      await tester.pumpAndSettle();
      expect(find.text('Kampala Makers'), findsWidgets);
      expect(find.text(_shopId), findsNothing);
      await tester.ensureVisible(find.text('Visit shop'));
      await tester.tap(find.text('Visit shop'));
      await tester.pumpAndSettle();
      expect(find.text('Shop opened: $_shopId'), findsOneWidget);
    },
  );

  testWidgets('specifications show declared labels and safe values', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: CommerceAttributes(
            values: {
              'condition': _uuid,
              'features': [
                'built_in',
                {'label': 'Detachable strap'},
                {'id': 'internal-bucket'},
              ],
              'weight': 2,
              'waterproof': true,
              'internal': {'db': 'opaque'},
              'sku': 'AB-123',
            },
            fields: [
              {
                'key': 'condition',
                'label': 'Condition',
                'options': [
                  {'value': _uuid, 'label': 'Like new'},
                ],
              },
              {
                'key': 'features',
                'options': [
                  {'value': 'built_in', 'label': 'Built in'},
                ],
              },
              {'key': 'weight', 'unit': 'kg'},
            ],
          ),
        ),
      ),
    );
    expect(find.text('Like new'), findsOneWidget);
    expect(find.text('Built in, Detachable strap'), findsOneWidget);
    expect(find.text('2 kg'), findsOneWidget);
    expect(find.text('Yes'), findsOneWidget);
    expect(find.text('AB-123'), findsOneWidget);
    expect(find.textContaining(_uuid), findsNothing);
    expect(find.textContaining('internal-bucket'), findsNothing);
    expect(find.textContaining('{db:'), findsNothing);
  });
}
