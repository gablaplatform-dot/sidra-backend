import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gabla_mobile/features/guest_houses/application/guest_house_providers.dart';
import 'package:gabla_mobile/features/guest_houses/domain/guest_house.dart';
import 'package:gabla_mobile/features/guest_houses/presentation/guest_house_host_screen.dart';
import 'package:gabla_mobile/features/professionals/professional_data.dart';
import 'package:gabla_mobile/features/professionals/professional_manage.dart';

// The form's ListView precedes the scrollables inside editable text fields.
Finder get _verticalScroll => find
    .descendant(of: find.byType(Form), matching: find.byType(Scrollable))
    .first;

void main() {
  testWidgets('guest house room editor exposes capacity and booking rates', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          hostGuestHouseSitesProvider.overrideWith(
            (_) async => [
              StaySite.fromJson({
                'id': 'site',
                'name': 'Garden court',
                'address': 'Kampala',
                'lat': .35,
                'lng': 32.61,
              }),
            ],
          ),
        ],
        child: const MaterialApp(home: GuestHouseHostScreen()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add room'));
    await tester.pumpAndSettle();
    expect(find.text('Maximum guests'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Hourly rate'),
      150,
      scrollable: _verticalScroll,
    );
    expect(find.textContaining('Hourly rate'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Daily rate'),
      150,
      scrollable: _verticalScroll,
    );
    expect(find.textContaining('Daily rate'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Accept new booking requests'),
      200,
      scrollable: _verticalScroll,
    );
    expect(find.text('Accept new booking requests'), findsOneWidget);
  });

  testWidgets('professional service editor does not ask for room inventory', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          managedProfessionalsProvider.overrideWith(
            (_) async => [
              Professional.fromJson({
                'id': 'pro',
                'name': 'Garden design',
                'profession': 'Designer',
                'location': 'Kampala',
                'photo': '',
              }),
            ],
          ),
        ],
        child: const MaterialApp(home: ManageProfessionalScreen(id: 'pro')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add a service'));
    await tester.pumpAndSettle();
    expect(find.text('Service details'), findsOneWidget);
    expect(find.text('Service name *'), findsOneWidget);
    expect(find.text('Price in UGX *'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Show this service'),
      200,
      scrollable: _verticalScroll,
    );
    expect(find.text('Show this service'), findsOneWidget);
    expect(find.text('Maximum guests'), findsNothing);
    expect(find.textContaining('Hourly rate'), findsNothing);
    expect(find.text('Accept new booking requests'), findsNothing);
  });
}
