import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../core/widgets/directory_widgets.dart';

import '../../core/media/media_upload_button.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/form_style.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../shop/presentation/commerce_widgets.dart';
import 'professional_data.dart';

class ProfessionalManageScreen extends ConsumerWidget {
  const ProfessionalManageScreen({super.key});

  Future<void> _add(BuildContext context, WidgetRef ref) async {
    final profile = await _openProfileForm(context);
    if (!context.mounted || profile == null) return;
    _refreshProfessionals(ref);
    final addOffer = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Profile created'),
        content: Text(
          'Add a service for ${profile.name} now, or come back to it later.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Later'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Add a service'),
          ),
        ],
      ),
    );
    if (!context.mounted || addOffer != true) return;
    await _openOfferForm(context, profile.id);
    if (context.mounted) _refreshProfessionals(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(managedProfessionalsProvider);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('My professionals')),
      floatingActionButton: profiles.hasValue
          ? FloatingActionButton.extended(
              onPressed: () => _add(context, ref),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add profile'),
            )
          : null,
      body: AsyncValueView(
        value: profiles,
        onRetry: () => ref.invalidate(managedProfessionalsProvider),
        data: (context, list) => ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 100),
          children: [
            if (list.isEmpty)
              Card(
                elevation: 0,
                color: colors.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(22),
                  child: Text(
                    'Create a professional profile to share your expertise, services and contact details.',
                    style: TextStyle(color: colors.onPrimaryContainer),
                  ),
                ),
              ),
            for (final profile in list)
              Card(
                margin: const EdgeInsets.only(bottom: 12),
                elevation: 0,
                clipBehavior: Clip.antiAlias,
                color: colors.surfaceContainer,
                child: DirectoryListTile(
                  leading: ClipOval(
                    child: SizedBox.square(
                      dimension: 48,
                      child: CommerceImage(profile.photo),
                    ),
                  ),
                  title: Text(
                    profile.name,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  subtitle: Text(
                    '${profile.profession} · ${profile.active ? 'Published' : 'Hidden'}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      context.push('$professionalManageRoot/${profile.id}'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class ManageProfessionalScreen extends ConsumerWidget {
  const ManageProfessionalScreen({super.key, required this.id});
  final String id;

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    Professional profile,
  ) async {
    final saved = await _openProfileForm(context, profile);
    if (context.mounted && saved != null) _refreshProfessionals(ref);
  }

  Future<void> _offer(
    BuildContext context,
    WidgetRef ref, [
    ProfessionalOffer? offer,
  ]) async {
    final saved = await _openOfferForm(context, id, offer);
    if (context.mounted && saved == true) _refreshProfessionals(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profiles = ref.watch(managedProfessionalsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Manage professional')),
      body: AsyncValueView(
        value: profiles,
        onRetry: () => ref.invalidate(managedProfessionalsProvider),
        data: (context, rows) {
          final profile = rows.where((item) => item.id == id).firstOrNull;
          if (profile == null) {
            return const Center(
              child: Text('Professional profile unavailable.'),
            );
          }
          final colors = Theme.of(context).colorScheme;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              Card(
                elevation: 0,
                color: colors.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    children: [
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: ClipOval(
                          child: SizedBox.square(
                            dimension: 48,
                            child: CommerceImage(profile.photo),
                          ),
                        ),
                        title: Text(
                          profile.name,
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        subtitle: Text(
                          '${profile.profession} · ${profile.active ? 'Published' : 'Hidden'}',
                        ),
                        textColor: colors.onPrimaryContainer,
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton(
                            onPressed: () => _edit(context, ref, profile),
                            child: const Text('Edit profile'),
                          ),
                          if (profile.active)
                            FilledButton.tonal(
                              onPressed: () =>
                                  context.push(professionalPath(id)),
                              child: const Text('Preview profile'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text('Services', style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              for (final offer in profile.services)
                Card.filled(
                  child: DirectoryListTile(
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(9),
                      child: SizedBox.square(
                        dimension: 40,
                        child: CommerceImage(offer.photos.firstOrNull),
                      ),
                    ),
                    title: Text(offer.name),
                    subtitle: Text(
                      '${formatUgx(offer.priceUgx)}${offer.active ? '' : ' · Hidden'}',
                    ),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _offer(context, ref, offer),
                  ),
                ),
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: () => _offer(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Add a service'),
              ),
            ],
          );
        },
      ),
    );
  }
}

void _refreshProfessionals(WidgetRef ref) {
  ref.invalidate(managedProfessionalsProvider);
  ref.invalidate(professionalSearchProvider);
  ref.invalidate(professionalProfileProvider);
  ref.invalidate(professionalDirectoryProvider);
}

Future<Professional?> _openProfileForm(
  BuildContext context, [
  Professional? profile,
]) => Navigator.of(context).push<Professional>(
  MaterialPageRoute(
    builder: (_) => GablaFormSurface(child: _ProfileForm(profile: profile)),
  ),
);

Future<bool?> _openOfferForm(
  BuildContext context,
  String profileId, [
  ProfessionalOffer? offer,
]) => Navigator.of(context).push<bool>(
  MaterialPageRoute(
    builder: (_) => GablaFormSurface(
      child: _OfferForm(profileId: profileId, offer: offer),
    ),
  ),
);

final _occupationPattern = RegExp(
  r"^[\p{L}][\p{L}\p{N}\s. &'’()/+-]*$",
  unicode: true,
);

class _ProfessionPicker extends ConsumerStatefulWidget {
  const _ProfessionPicker({this.current});
  final String? current;

  @override
  ConsumerState<_ProfessionPicker> createState() => _ProfessionPickerState();
}

class _ProfessionPickerState extends ConsumerState<_ProfessionPicker> {
  String _input = '';

  @override
  Widget build(BuildContext context) {
    final options = ref.watch(professionOptionsProvider);
    final input = _input.trim();
    final query = input.toLowerCase();
    final matches = [
      for (final name in options.valueOrNull ?? const <String>[])
        if (name.toLowerCase().contains(query)) name,
    ];
    final custom =
        input.length >= 2 &&
        _occupationPattern.hasMatch(input) &&
        !matches.any((name) => name.toLowerCase() == query);
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: FractionallySizedBox(
          heightFactor: .78,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
                child: TextField(
                  autofocus: true,
                  maxLength: 80,
                  onChanged: (value) => setState(() => _input = value),
                  decoration: const InputDecoration(
                    counterText: '',
                    labelText: 'Find a profession',
                    hintText: 'Doctor, photographer, architect',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
                  children: [
                    if (custom)
                      DirectoryListTile(
                        leading: const Icon(Icons.add_circle_outline),
                        title: Text('Use “$input”'),
                        subtitle: const Text('Add a custom profession'),
                        onTap: () => Navigator.pop(context, input),
                      ),
                    if (options.isLoading) const PageLoadingPlaceholder(),
                    if (options.hasError)
                      DirectoryListTile(
                        title: const Text('Could not load professions'),
                        trailing: const Icon(Icons.refresh),
                        onTap: () => ref.invalidate(professionOptionsProvider),
                      ),
                    for (final name in matches)
                      DirectoryListTile(
                        title: Text(name),
                        trailing: widget.current == name
                            ? const Icon(Icons.check)
                            : null,
                        onTap: () => Navigator.pop(context, name),
                      ),
                    if (query.isNotEmpty &&
                        matches.isEmpty &&
                        !custom &&
                        !options.isLoading)
                      const DirectoryListTile(
                        title: Text(
                          'Enter a profession using letters and spaces.',
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({this.profile});
  final Professional? profile;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile?.name);
  late final _location = TextEditingController(text: widget.profile?.location);
  late final _bio = TextEditingController(text: widget.profile?.bio);
  late final _phone = TextEditingController(text: widget.profile?.phone);
  late String? _profession = widget.profile?.profession;
  late final _photo = <String>[
    if (widget.profile != null) widget.profile!.photo,
  ];
  late final _gallery = [...?widget.profile?.gallery];
  late bool _showGallery = widget.profile?.showGallery ?? false;
  late bool _active = widget.profile?.active ?? true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [_name, _location, _bio, _phone]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _chooseProfession() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (_) => _ProfessionPicker(current: _profession),
    );
    if (selected != null && mounted) setState(() => _profession = selected);
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    if (_profession == null || _photo.isEmpty) {
      setState(
        () =>
            _error = 'Choose a profession and upload a profile photo or logo.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final profile = await ref
          .read(professionalRepositoryProvider)
          .saveProfile(widget.profile?.id, {
            'profession': _profession,
            'name': _name.text.trim(),
            'location': _location.text.trim(),
            'bio': _bio.text.trim(),
            'phone': _phone.text.trim(),
            'photo': _photo.single,
            'showGallery': _showGallery,
            'gallery': _gallery,
            'active': _active,
          });
      if (mounted) Navigator.pop(context, profile);
    } catch (error) {
      if (mounted) setState(() => _error = _saveError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Editor(
    title: widget.profile == null ? 'Add a professional' : 'Edit professional',
    heading: 'Profile information',
    subtitle: 'Use a name and photo or logo that customers will recognize.',
    form: _form,
    saving: _saving,
    error: _error,
    submitLabel: widget.profile == null ? 'Create profile' : 'Save changes',
    onSubmit: _submit,
    fields: [
      FilledButton.tonalIcon(
        onPressed: _chooseProfession,
        icon: const Icon(Icons.work_outline),
        label: Text(_profession == null ? 'Choose profession *' : _profession!),
      ),
      _field(_name, 'Name or practice name *', 'e.g. Amani Design Studio', 100),
      _field(_location, 'Location *', 'e.g. Ntinda, Kampala', 120),
      _field(
        _bio,
        'About the professional *',
        'Describe their experience and the work they do',
        2500,
        lines: 4,
        min: 10,
      ),
      TextFormField(
        controller: _phone,
        keyboardType: TextInputType.phone,
        maxLength: 24,
        decoration: const InputDecoration(
          labelText: 'Contact phone *',
          hintText: '+256 700 000 000',
          helperText: 'Customers can reveal this number on the contact screen.',
          counterText: '',
        ),
        validator: (value) =>
            RegExp(r'^\+?[0-9][0-9 ()-]{6,22}[0-9]$').hasMatch(value!.trim())
            ? null
            : 'Enter a valid phone number.',
      ),
      _MediaField(
        title: 'Profile photo or logo *',
        photos: _photo,
        limit: 1,
        onChange: () => setState(() {}),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _showGallery,
        title: const Text('Show Gallery tab'),
        subtitle: const Text('Let customers see more photos on the profile.'),
        onChanged: (value) => setState(() => _showGallery = value),
      ),
      if (_showGallery)
        _MediaField(
          title: 'Gallery photos',
          photos: _gallery,
          limit: 12,
          onChange: () => setState(() {}),
        ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _active,
        title: const Text('Publish profile'),
        onChanged: (value) => setState(() => _active = value),
      ),
    ],
  );
}

class _OfferForm extends ConsumerStatefulWidget {
  const _OfferForm({required this.profileId, this.offer});
  final String profileId;
  final ProfessionalOffer? offer;

  @override
  ConsumerState<_OfferForm> createState() => _OfferFormState();
}

class _OfferFormState extends ConsumerState<_OfferForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.offer?.name);
  late final _price = TextEditingController(
    text: widget.offer?.priceUgx.toString(),
  );
  late final _description = TextEditingController(
    text: widget.offer?.description,
  );
  late final _photos = [...?widget.offer?.photos];
  late bool _active = widget.offer?.active ?? true;
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_form.currentState!.validate()) return;
    if (_photos.isEmpty) {
      setState(() => _error = 'Upload at least one service photo.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(professionalRepositoryProvider)
          .saveOffer(widget.profileId, widget.offer?.id, {
            'name': _name.text.trim(),
            'priceUgx': int.parse(_price.text),
            'description': _description.text.trim(),
            'photos': List<String>.of(_photos),
            'active': _active,
          });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = _saveError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _Editor(
    title: widget.offer == null ? 'Add a service' : 'Edit service',
    heading: 'Service details',
    subtitle: 'Describe what you offer and show customers an example.',
    form: _form,
    saving: _saving,
    error: _error,
    submitLabel: widget.offer == null ? 'Add service' : 'Save changes',
    onSubmit: _submit,
    fields: [
      _field(_name, 'Service name *', 'e.g. Building plan consultation', 100),
      TextFormField(
        controller: _price,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        maxLength: 9,
        decoration: const InputDecoration(
          labelText: 'Price in UGX *',
          hintText: '50000',
          counterText: '',
        ),
        validator: (value) {
          final price = int.tryParse(value ?? '');
          return price == null || price > 100000000
              ? 'Enter a price between UGX 0 and 100,000,000.'
              : null;
        },
      ),
      _field(
        _description,
        'Description',
        'What does the service include?',
        1500,
        lines: 3,
        min: 0,
      ),
      _MediaField(
        title: 'Service photos *',
        photos: _photos,
        limit: 12,
        onChange: () => setState(() {}),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: _active,
        title: const Text('Show this service'),
        onChanged: (value) => setState(() => _active = value),
      ),
    ],
  );
}

String _saveError(Object error) =>
    error is ApiException ? error.message : 'Could not save. Try again.';

Widget _field(
  TextEditingController controller,
  String label,
  String hint,
  int max, {
  int lines = 1,
  int min = 2,
}) => TextFormField(
  controller: controller,
  maxLength: max,
  maxLines: lines,
  textCapitalization: lines == 1
      ? TextCapitalization.words
      : TextCapitalization.sentences,
  decoration: InputDecoration(
    labelText: label,
    hintText: hint,
    counterText: '',
  ),
  validator: (value) => (value?.trim().length ?? 0) < min
      ? 'Enter at least $min characters.'
      : null,
);

class _Editor extends StatelessWidget {
  const _Editor({
    required this.title,
    required this.heading,
    required this.subtitle,
    required this.form,
    required this.saving,
    required this.error,
    required this.submitLabel,
    required this.onSubmit,
    required this.fields,
  });
  final String title, heading, subtitle, submitLabel;
  final String? error;
  final GlobalKey<FormState> form;
  final bool saving;
  final VoidCallback onSubmit;
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !saving,
      child: Scaffold(
        appBar: AppBar(title: Text(title)),
        body: SafeArea(
          top: false,
          child: Form(
            key: form,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(heading, style: theme.textTheme.titleLarge),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        style: TextStyle(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 18),
                      AbsorbPointer(
                        absorbing: saving,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final field in fields)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: field,
                              ),
                          ],
                        ),
                      ),
                      if (error != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            error!,
                            style: TextStyle(color: theme.colorScheme.error),
                          ),
                        ),
                      FilledButton(
                        onPressed: saving ? null : onSubmit,
                        child: Text(saving ? 'Saving…' : submitLabel),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _MediaField extends StatelessWidget {
  const _MediaField({
    required this.title,
    required this.photos,
    required this.limit,
    required this.onChange,
  });
  final String title;
  final List<String> photos;
  final int limit;
  final VoidCallback onChange;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (photos.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final url in photos)
                  Stack(
                    alignment: Alignment.topRight,
                    children: [
                      ClipRRect(
                        borderRadius: BorderRadius.circular(13),
                        child: SizedBox.square(
                          dimension: 90,
                          child: CommerceImage(url),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Remove photo',
                        iconSize: 17,
                        onPressed: () {
                          photos.remove(url);
                          onChange();
                        },
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        if (photos.length < limit)
          MediaUploadButton(
            folder: 'listing-media',
            video: false,
            label: 'Upload photo',
            onUploaded: (url) {
              if (photos.length >= limit || photos.contains(url)) return;
              photos.add(url);
              onChange();
            },
          ),
      ],
    );
  }
}
