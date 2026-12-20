import '../../../core/location/google_place_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/form_wizard.dart';
import '../../../core/theme/form_style.dart';
import '../../shop/presentation/commerce_widgets.dart';
import '../../workspace/presentation/workspace_form.dart';
import '../../categories/application/category_providers.dart';
import '../application/provider_onboarding_providers.dart';
import '../domain/provider_invite.dart';

/// `/provider/onboarding?token=...` - completing an admin-sent provider
/// invite. There is no self-serve "become a provider" flow on the web app
/// either (see `ProviderInvite`'s doc comment), so without a token this is
/// just an explanation, not a form.
class ProviderOnboardingScreen extends ConsumerWidget {
  const ProviderOnboardingScreen({super.key, this.token});

  final String? token;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (token == null || token!.isEmpty) {
      return Scaffold(
        appBar: const CommerceAppBar(title: 'Your business invitation'),
        body: ListView(
          padding: const EdgeInsets.all(22),
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(26),
              child: Image.asset(
                'assets/artwork/services.jpg',
                height: 230,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(height: 26),
            Text(
              'A new home for\nyour business.',
              style: Theme.of(context).textTheme.headlineLarge,
            ),
            const SizedBox(height: 16),
            const Text(
              'Your Gabla business profile starts with an invitation from the team. Open your invitation link or paste it below to continue.',
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => showWorkspaceForm(
                context,
                title: 'Open provider invitation',
                action: 'Continue',
                fields: const [
                  WorkspaceField(
                    'invite',
                    'Invitation link or code',
                    required: true,
                  ),
                ],
                save: (values) async {
                  final raw = '${values['invite']}'.trim(),
                      token = Uri.tryParse(
                        '${values['invite']}',
                      )?.queryParameters['token'];
                  context.go(
                    '/provider/onboarding?token=${Uri.encodeComponent(token ?? raw)}',
                  );
                },
              ),
              child: const Text('Open my invitation'),
            ),
          ],
        ),
      );
    }

    final invite = ref.watch(providerInviteProvider(token!));
    return Scaffold(
      appBar: AppBar(title: const Text('Complete your provider profile')),
      body: AsyncValueView<ProviderInvite>(
        value: invite,
        onRetry: () => ref.invalidate(providerInviteProvider(token!)),
        data: (context, inv) => _OnboardingBody(token: token!, invite: inv),
      ),
    );
  }
}

class _OnboardingBody extends ConsumerStatefulWidget {
  const _OnboardingBody({required this.token, required this.invite});

  final String token;
  final ProviderInvite invite;

  @override
  ConsumerState<_OnboardingBody> createState() => _OnboardingBodyState();
}

class _OnboardingBodyState extends ConsumerState<_OnboardingBody> {
  late final _businessName = TextEditingController(
    text: widget.invite.businessName,
  );
  late final _description = TextEditingController(
    text: widget.invite.description ?? '',
  );
  late final _email = TextEditingController(
    text: widget.invite.contact.email ?? widget.invite.email,
  );
  late final _phone = TextEditingController(
    text: widget.invite.contact.phone ?? widget.invite.phone ?? '',
  );
  late final _whatsapp = TextEditingController(
    text: widget.invite.contact.whatsapp ?? '',
  );
  late final _website = TextEditingController(
    text: widget.invite.contact.website ?? '',
  );
  late final _address = TextEditingController(
    text: widget.invite.location.address ?? '',
  );
  late final _city = TextEditingController(
    text: widget.invite.location.city ?? '',
  );
  late final _region = TextEditingController(
    text: widget.invite.location.region ?? '',
  );
  late final _country = TextEditingController(
    text: widget.invite.location.country ?? '',
  );
  static const _profileSteps = [
    (
      'About your business',
      'Add your business name, description and category.',
    ),
    (
      'How can customers reach you?',
      'Add the contact details for your business.',
    ),
    (
      'Where is your business?',
      'Enter your address or choose the location on the map.',
    ),
  ];
  int _profileStep = 0;
  String? _categoryId;
  Map<String, dynamic>? _geo;

  @override
  void initState() {
    super.initState();
    _categoryId = widget.invite.categoryId;
    _geo = widget.invite.location.geo;
  }

  @override
  void dispose() {
    for (final c in [
      _businessName,
      _description,
      _email,
      _phone,
      _whatsapp,
      _website,
      _address,
      _city,
      _region,
      _country,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controllerState = ref.watch(providerOnboardingControllerProvider);
    final effectiveStep =
        widget.invite.alreadyRegistered &&
            controllerState.step == OnboardingStep.form
        ? OnboardingStep.linkGoogle
        : controllerState.step;

    return switch (effectiveStep) {
      OnboardingStep.form => _buildForm(context, controllerState),
      OnboardingStep.linkGoogle => _buildLinkGoogle(context, controllerState),
      OnboardingStep.done => _buildDone(context),
    };
  }

  Widget _buildForm(BuildContext context, ProviderOnboardingState state) {
    final categories = ref.watch(directoryCategoriesProvider);
    final (title, description) = _profileSteps[_profileStep];
    final isLast = _profileStep == _profileSteps.length - 1;

    Widget field(
      String label,
      TextEditingController controller,
      String lockKey,
    ) {
      final locked = widget.invite.isLocked(lockKey);
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: GablaFormLabel(
          label: label,
          child: locked
              ? InputDecorator(
                  decoration: const InputDecoration(
                    suffixIcon: Tooltip(
                      message: 'Set by Gabla',
                      child: Icon(Icons.lock_outline, size: 18),
                    ),
                  ),
                  child: Text(controller.text.isEmpty ? '—' : controller.text),
                )
              : TextField(controller: controller, enabled: !state.loading),
        ),
      );
    }

    final fields = switch (_profileStep) {
      0 => [
        field('Business name', _businessName, 'businessName'),
        field('Description', _description, 'description'),
        GablaFormLabel(
          label: 'Category',
          child: categories.when(
            data: (items) => DropdownButtonFormField<String>(
              initialValue: items.any((c) => c.id == _categoryId)
                  ? _categoryId
                  : null,
              items: items
                  .map(
                    (c) => DropdownMenuItem(value: c.id, child: Text(c.name)),
                  )
                  .toList(),
              onChanged: (value) => setState(() => _categoryId = value),
              isExpanded: true,
              decoration: const InputDecoration(),
            ),
            loading: () => const LinearProgressIndicator(),
            error: (_, _) => const Text('Could not load categories.'),
          ),
        ),
      ],
      1 => [
        field('Email', _email, 'contact.email'),
        field('Phone', _phone, 'contact.phone'),
        field('WhatsApp', _whatsapp, 'contact.whatsapp'),
        field('Website', _website, 'contact.website'),
      ],
      _ => [
        field('Address', _address, 'location.address'),
        if (!widget.invite.isLocked('location.address') &&
            !widget.invite.isLocked('location.geo'))
          TextButton.icon(
            icon: const Icon(Icons.pin_drop_outlined),
            label: const Text('Choose business location with Google'),
            onPressed: () async {
              final point = await pickGoogleLocation(
                context,
                title: 'Choose your business location',
              );
              if (point == null || !mounted) return;
              setState(() {
                _address.text = point.address;
                _geo = {
                  'type': 'Point',
                  'coordinates': [point.lng, point.lat],
                };
              });
            },
          ),
        field('City', _city, 'location.city'),
        field('Region', _region, 'location.region'),
        field('Country', _country, 'location.country'),
      ],
    };
    return FormWizard(
      step: _profileStep,
      totalSteps: _profileSteps.length + 1,
      title: title,
      description: description,
      children: fields,
      busy: state.loading,
      error: isLast ? state.error : null,
      actionLabel: state.loading
          ? 'Saving…'
          : isLast
          ? 'Save and continue'
          : 'Next',
      onBack: _profileStep == 0 ? null : () => _goToStep(_profileStep - 1),
      onNext: () {
        if (!isLast) {
          _goToStep(_profileStep + 1);
          return;
        }
        FocusManager.instance.primaryFocus?.unfocus();
        ref
            .read(providerOnboardingControllerProvider.notifier)
            .submitProfile(
              token: widget.token,
              businessName: _businessName.text.trim(),
              description: _description.text.trim(),
              contact: ProviderContactInfo(
                email: _email.text.trim(),
                phone: _phone.text.trim(),
                whatsapp: _whatsapp.text.trim(),
                website: _website.text.trim(),
              ),
              location: ProviderLocationInfo(
                address: _address.text.trim(),
                geo: _geo,
                city: _city.text.trim(),
                region: _region.text.trim(),
                country: _country.text.trim(),
              ),
              categoryId: _categoryId,
            );
      },
    );
  }

  void _goToStep(int step) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() => _profileStep = step);
  }

  Widget _buildLinkGoogle(BuildContext context, ProviderOnboardingState state) {
    return FormWizard(
      step: _profileSteps.length,
      totalSteps: _profileSteps.length + 1,
      title: 'Connect your Google account',
      description: widget.invite.alreadyRegistered
          ? 'This invitation was already completed. Sign in with Google to continue.'
          : 'Your profile is ready. Sign in with Google to activate your provider account.',
      children: const [],
      busy: state.loading,
      error: state.error,
      actionLabel: state.loading ? 'Connecting…' : 'Continue with Google',
      onNext: () => ref
          .read(providerOnboardingControllerProvider.notifier)
          .linkGoogleAccount(widget.token),
    );
  }

  Widget _buildDone(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.check_circle, color: Colors.green, size: 48),
          const SizedBox(height: 16),
          const Text(
            'Your provider account is ready!',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 20),
          ElevatedButton(
            onPressed: () => context.go('/profile'),
            child: const Text('Go to profile'),
          ),
        ],
      ),
    );
  }
}
