import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gabla_mobile/core/theme/app_theme.dart';
import 'package:gabla_mobile/core/theme/app_theme_style.dart';
import 'package:gabla_mobile/features/provider/presentation/listing_form_screen.dart';

Future<void> openRental(WidgetTester tester, {required bool editing}) async {
  await tester.binding.setSurfaceSize(const Size(360, 780));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        rentalListingFormDataProvider.overrideWith(
          (ref, id) async => {
            'products': [],
            'services': [
              {
                'id': 'rental',
                'name': 'Renting',
                'listingFields': [
                  {
                    'key': 'propertyType',
                    'label': 'Property type',
                    'required': true,
                    'options': ['House', 'Apartment'],
                  },
                  {'key': 'bedrooms', 'label': 'Bedrooms', 'type': 'number'},
                  {'key': 'bedrooms', 'label': 'Bedrooms', 'type': 'number'},
                  {'key': 'bathrooms', 'label': 'Bathrooms', 'type': 'number'},
                  {
                    'key': 'deposit',
                    'label': 'Security deposit',
                    'type': 'number',
                  },
                ],
              },
            ],
            'collections': [],
            'provider': {'categoryId': 'business'},
            'listing': editing
                ? {
                    'name': 'Garden apartment',
                    'type': 'service',
                    'serviceCategoryId': 'rental',
                    'customFields': {
                      'propertyType': 'Apartment',
                      'deposit': 200000,
                    },
                    'lat': 0.34,
                    'lng': 32.58,
                    'address': 'Kampala',
                    'media': {'imageUrl': 'https://example.test/rental.jpg'},
                  }
                : null,
          },
        ),
      ],
      child: MaterialApp(
        theme: AppTheme.resolve(AppThemeStyle.gabla, Brightness.light),
        home: ListingFormScreen(
          rentalOnly: true,
          listingId: editing ? 'existing' : null,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'new rental validates details and requires a confirmed location',
    (tester) async {
      await openRental(tester, editing: false);
      expect(find.text('Step 1 of 4'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Choose Property type.'), findsOneWidget);
      expect(find.text('Listing name'), findsNothing);
      expect(find.text('Category / subcategory'), findsNothing);
      expect(find.text('Description'), findsNothing);
      expect(find.text('Number of bedrooms'), findsOneWidget);
      expect(find.text('Number of bathrooms'), findsOneWidget);
      final property = find.widgetWithText(ChoiceChip, 'Apartment');
      await tester.ensureVisible(property);
      await tester.tap(property);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Step 2 of 4'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(
        find.text('Detect and confirm the property’s location first.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(property).selected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'editing a rental preserves its values and requires a listing role',
    (tester) async {
      await openRental(tester, editing: true);
      for (final step in ['Step 2 of 4', 'Step 3 of 4', 'Step 4 of 4']) {
        await tester.tap(find.text('Next'));
        await tester.pumpAndSettle();
        expect(find.text(step), findsOneWidget);
        if (step == 'Step 3 of 4') {
          expect(find.text('Retake cover photo'), findsOneWidget);
        }
      }
      expect(find.text('Save listing'), findsOneWidget);
      expect(find.text('Monthly rent (UGX)'), findsOneWidget);
      final deposit = find.text('Security deposit');
      await tester.ensureVisible(deposit);
      expect(find.text('200000'), findsOneWidget);

      final rent = find.widgetWithText(TextFormField, 'e.g. 500000');
      await tester.ensureVisible(rent);
      await tester.enterText(rent, '500000');
      await tester.tap(find.text('Save listing'));
      await tester.pumpAndSettle();
      expect(find.text('Choose Listing role.'), findsOneWidget);

      final broker = find.widgetWithText(ChoiceChip, 'Broker');
      await tester.ensureVisible(broker);
      expect(find.widgetWithText(ChoiceChip, 'Owner'), findsOneWidget);
      expect(
        find.widgetWithText(ChoiceChip, 'Property manager'),
        findsOneWidget,
      );
      await tester.tap(broker);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(tester.widget<ChoiceChip>(broker).selected, isTrue);
      expect(tester.takeException(), isNull);
    },
  );
}
