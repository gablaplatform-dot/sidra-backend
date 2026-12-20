import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:gabla_mobile/core/theme/app_theme.dart';
import 'package:gabla_mobile/core/theme/app_theme_style.dart';
import 'package:gabla_mobile/core/theme/form_style.dart';
import 'package:gabla_mobile/core/widgets/async_value_view.dart';
import 'package:gabla_mobile/features/settings/data/theme_preferences_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

double _contrast(Color a, Color b) {
  final first = a.computeLuminance();
  final second = b.computeLuminance();
  return (math.max(first, second) + .05) / (math.min(first, second) + .05);
}

void main() {
  test(
    'appearance starts in light mode and respects saved preferences',
    () async {
      SharedPreferences.setMockInitialValues({});
      expect((await ThemePreferencesStore().read()).mode, ThemeMode.light);
      SharedPreferences.setMockInitialValues({'gabla_theme_mode': 'dark'});
      expect((await ThemePreferencesStore().read()).mode, ThemeMode.dark);
    },
  );

  testWidgets('chip labels have contrast in every theme and on light forms', (
    tester,
  ) async {
    const unselectedChoice = 'Unselected choice';
    const selectedChoice = 'Selected choice';
    const unselectedFilter = 'Unselected filter';
    const selectedFilter = 'Selected filter';
    final chips = Wrap(
      children: [
        ChoiceChip(
          label: const Text(unselectedChoice),
          onSelected: (_) {},
          selected: false,
        ),
        ChoiceChip(
          label: const Text(selectedChoice),
          onSelected: (_) {},
          selected: true,
        ),
        FilterChip(
          label: const Text(unselectedFilter),
          onSelected: (_) {},
          selected: false,
        ),
        FilterChip(
          label: const Text(selectedFilter),
          onSelected: (_) {},
          selected: true,
        ),
      ],
    );
    for (final style in AppThemeStyle.values) {
      for (final brightness in Brightness.values) {
        for (final form in [false, true]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.resolve(style, brightness),
              home: Scaffold(
                body: form ? GablaFormSurface(child: chips) : chips,
              ),
            ),
          );
          await tester.pumpAndSettle();
          for (final (label, selected, choice) in [
            (unselectedChoice, false, true),
            (selectedChoice, true, true),
            (unselectedFilter, false, false),
            (selectedFilter, true, false),
          ]) {
            final context = tester.element(find.text(label));
            final chip = ChipTheme.of(context);
            final foreground = DefaultTextStyle.of(context).style.color!;
            final background = selected
                ? (choice ? chip.secondarySelectedColor : chip.selectedColor)!
                : chip.backgroundColor!;
            expect(
              _contrast(foreground, background),
              greaterThanOrEqualTo(4.5),
              reason: '${style.name} ${brightness.name}, form=$form, $label',
            );
          }
        }
      }
    }
  });

  testWidgets(
    'shared loading state shows static placeholders instead of a spinner',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: AsyncValueView<int>(
              value: const AsyncLoading(),
              data: (_, data) => Text('$data'),
            ),
          ),
        ),
      );
      expect(find.byType(PageLoadingPlaceholder), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
    },
  );
}
