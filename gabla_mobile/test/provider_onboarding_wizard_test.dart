import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:gabla_mobile/core/theme/app_theme.dart';
import 'package:gabla_mobile/core/theme/app_theme_style.dart';
import 'package:gabla_mobile/core/theme/form_style.dart';
import 'package:gabla_mobile/features/categories/application/category_providers.dart';
import 'package:gabla_mobile/features/provider/application/provider_onboarding_providers.dart';
import 'package:gabla_mobile/features/provider/domain/provider_invite.dart';
import 'package:gabla_mobile/features/provider/presentation/provider_onboarding_screen.dart';

class _Onboarding extends ProviderOnboardingController {
  Map<String, dynamic>? profile;
  String? linkedToken;

  @override
  Future<void> submitProfile({
    required String token,
    required String businessName,
    String? description,
    required ProviderContactInfo contact,
    required ProviderLocationInfo location,
    String? categoryId,
  }) async {
    profile = {
      'token': token,
      'businessName': businessName,
      'description': description,
      'contact': contact.toJson(),
      'location': location.toJson(),
      'categoryId': categoryId,
    };
    state = const ProviderOnboardingState(step: OnboardingStep.linkGoogle);
  }

  @override
  Future<void> linkGoogleAccount(String token) async {
    linkedToken = token;
    state = const ProviderOnboardingState(step: OnboardingStep.done);
  }
}

void main() {
  const token = 'fixture-invite';

  Future<_Onboarding> open(WidgetTester tester, String status) async {
    await tester.binding.setSurfaceSize(const Size(360, 740));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final controller = _Onboarding();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          providerInviteProvider(token).overrideWith(
            (ref) async => ProviderInvite(
              email: 'business@example.test',
              businessName: 'Fixture business',
              description: 'Initial description',
              contact: const ProviderContactInfo(whatsapp: '0700000000'),
              location: const ProviderLocationInfo(
                city: 'Kampala',
                country: 'Uganda',
              ),
              categoryId: 'fixture-category',
              onboardingStatus: status,
              lockedFields: const {'businessName'},
            ),
          ),
          directoryCategoriesProvider.overrideWith((ref) async => []),
          providerOnboardingControllerProvider.overrideWith(() => controller),
        ],
        child: MaterialApp(
          theme: AppTheme.resolve(AppThemeStyle.gabla, Brightness.light),
          home: const ProviderOnboardingScreen(token: token),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return controller;
  }

  Finder field(String label) => find.descendant(
    of: find.widgetWithText(GablaFormLabel, label),
    matching: find.byType(TextField),
  );

  Future<void> tap(WidgetTester tester, String label) async {
    await tester.tap(find.text(label));
    await tester.pumpAndSettle();
  }

  testWidgets('wizard keeps edits and submits the same profile fields', (
    tester,
  ) async {
    final controller = await open(tester, 'pending');
    expect(find.text('Step 1 of 4'), findsOneWidget);
    final activeColors = AppTheme.resolve(
      AppThemeStyle.gabla,
      Brightness.light,
    ).colorScheme;
    final next = tester.element(find.widgetWithText(FilledButton, 'Next'));
    final buttonStyle = Theme.of(next).filledButtonTheme.style!;
    expect(buttonStyle.backgroundColor!.resolve({}), activeColors.primary);
    expect(buttonStyle.foregroundColor!.resolve({}), activeColors.onPrimary);
    expect(
      tester
          .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
          .color,
      activeColors.primary,
    );

    expect(find.text('Fixture business'), findsOneWidget);
    expect(field('Business name'), findsNothing);
    await tester.enterText(field('Description'), 'Updated description');
    await tap(tester, 'Next');
    await tester.enterText(field('Phone'), '0711111111');
    await tap(tester, 'Back');
    expect(find.text('Updated description'), findsOneWidget);
    await tap(tester, 'Next');
    expect(find.text('0711111111'), findsOneWidget);
    expect(controller.profile, isNull);
    await tap(tester, 'Next');
    expect(find.text('Step 3 of 4'), findsOneWidget);
    expect(find.text('Choose business location with Google'), findsOneWidget);
    await tester.enterText(field('Address'), 'Fixture address');
    await tap(tester, 'Save and continue');
    expect(controller.profile, {
      'token': token,
      'businessName': 'Fixture business',
      'description': 'Updated description',
      'contact': {
        'email': 'business@example.test',
        'phone': '0711111111',
        'whatsapp': '0700000000',
        'website': '',
      },
      'location': {
        'address': 'Fixture address',
        'city': 'Kampala',
        'region': '',
        'country': 'Uganda',
      },
      'categoryId': 'fixture-category',
    });
    expect(find.text('Step 4 of 4'), findsOneWidget);
    await tap(tester, 'Continue with Google');
    expect(controller.linkedToken, token);
    expect(find.text('Go to profile'), findsOneWidget);
  });

  testWidgets(
    'already registered invitations open directly at Google sign-in',
    (tester) async {
      final controller = await open(tester, 'registered');
      expect(find.text('Step 4 of 4'), findsOneWidget);
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(find.text('Back'), findsNothing);
      expect(controller.profile, isNull);
    },
  );
}
