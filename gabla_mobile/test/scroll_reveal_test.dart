import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visibility_detector/visibility_detector.dart';
import 'package:gabla_mobile/core/motion/design_transitions.dart';
import 'package:gabla_mobile/features/settings/application/theme_controller.dart';
import 'package:gabla_mobile/features/settings/presentation/appearance_screen.dart';
import 'package:gabla_mobile/core/theme/app_theme_style.dart';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    VisibilityDetectorController.instance.updateInterval = Duration.zero;
  });
  testWidgets('cards appear immediately on scroll and on return', (
    tester,
  ) async {
    final scroll = ScrollController();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              controller: scroll,
              child: const Column(
                children: [
                  SizedBox(height: 1100),
                  DesignEntrance(
                    child: SizedBox(height: 150, child: Text('Reveal me')),
                  ),
                  SizedBox(height: 1100),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final card = find.text('Reveal me');
    expect(card.hitTestable(), findsNothing);
    expect(find.byType(Opacity), findsNothing);
    for (final offset in [1000.0, 0.0, 1000.0]) {
      scroll.jumpTo(offset);
      await tester.pump();
      expect(card.hitTestable(), offset == 0 ? findsNothing : findsOneWidget);
      expect(find.byType(Opacity), findsNothing);
      expect(tester.binding.hasScheduledFrame, false);
    }
    await tester.pumpWidget(const SizedBox());
    scroll.dispose();
  });
  testWidgets(
    'palette choice changes colors without selecting a different layout',
    (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: AppearanceScreen()),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Palettes'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Ocean'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ocean'));
      await tester.pumpAndSettle();
      final preferences = container.read(themeControllerProvider);
      expect(preferences.style, AppThemeStyle.gabla);
      expect(preferences.colors.first, const Color(0xFF075A69));
      await tester.tap(find.text('Designs'));
      await tester.pumpAndSettle();
      expect(find.text('Layout design'), findsOneWidget);
      expect(find.text('Ocean'), findsNothing);
    },
  );
}
