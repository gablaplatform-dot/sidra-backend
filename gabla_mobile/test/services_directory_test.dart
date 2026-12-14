import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/core/theme/app_theme.dart';
import 'package:gabla_mobile/core/theme/app_theme_style.dart';
import 'package:gabla_mobile/features/education/education_data.dart';
import 'package:gabla_mobile/features/guest_houses/domain/guest_house.dart';
import 'package:gabla_mobile/features/professionals/professional_data.dart';
import 'package:gabla_mobile/features/services/presentation/services_screen.dart';
import 'package:gabla_mobile/features/venues/venue_data.dart';
import 'package:go_router/go_router.dart';

void main() {
  testWidgets('services fit at narrow width and filter by group and search', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 650));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resolve(AppThemeStyle.cinematic, Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(1.35)),
          child: child!,
        ),
        home: const ServicesScreen(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Renting'), findsOneWidget);
    expect(find.text('Guest Houses'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Professionals'),
      100,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Professionals'), findsOneWidget);
    await tester.ensureVisible(find.text('Stays & rentals'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stays & rentals'));
    await tester.pumpAndSettle();
    expect(find.text('Renting'), findsNothing);

    await tester.enterText(find.byType(TextField), 'airbnb');
    await tester.pumpAndSettle();
    expect(find.text('Guest Houses'), findsOneWidget);
    expect(find.text('Professionals'), findsNothing);

    await tester.tap(find.byTooltip('Filter services'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Local experts'));
    await tester.pumpAndSettle();
    expect(find.text('No matching services'), findsOneWidget);
    await tester.tap(find.text('Show all services'));
    await tester.pumpAndSettle();
    expect(find.text('Renting'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Professionals'),
      100,
      scrollable: find.descendant(
        of: find.byType(ListView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Professionals'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('service rows keep their real destinations', (tester) async {
    final router = GoRouter(
      initialLocation: '/services',
      routes: [
        GoRoute(path: '/services', builder: (_, _) => const ServicesScreen()),
        for (final path in [
          '/services/renting',
          stayRoot,
          professionalRoot,
          venueRoot,
          educationRoot,
        ])
          GoRoute(
            path: path,
            builder: (_, _) => Scaffold(body: Text('Opened $path')),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    for (final (label, path) in [
      ('Renting', '/services/renting'),
      ('Guest Houses', stayRoot),
      ('Venues', venueRoot),
      ('Professionals', professionalRoot),
      ('Education', educationRoot),
    ]) {
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text(label).hitTestable(),
        100,
        scrollable: find.descendant(
          of: find.byType(ListView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      expect(find.text('Opened $path'), findsOneWidget);
      router.pop();
    }
  });
}
