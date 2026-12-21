import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gabla_mobile/features/services/presentation/service_action_bar.dart';

void main() {
  testWidgets('booking action wraps on a narrow screen with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(280, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    var tapped = false;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(2.5)),
          child: child!,
        ),
        home: Scaffold(
          bottomNavigationBar: ServiceActionBar(
            child: FilledButton(
              onPressed: () => tapped = true,
              child: const Text(bookingRequestLabel),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    final action = find.byType(FilledButton);
    expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
    await tester.tap(action);
    expect(tapped, isTrue);
  });
}
