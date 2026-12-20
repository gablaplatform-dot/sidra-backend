import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/location/google_place_picker.dart';
import '../../core/media/media_upload_button.dart';
import '../../core/network/api_exception.dart';
import '../../core/theme/form_style.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../../core/widgets/directory_widgets.dart';
import '../ride/domain/ride_location.dart';
import 'education_browse.dart';
import 'education_data.dart';

void _refresh(WidgetRef ref, String id) {
  ref.invalidate(educationManagedProvider);
  ref.invalidate(educationManagedDetailProvider(id));
  ref.invalidate(educationDetailProvider(id));
  ref.invalidate(educationSearchProvider);
}

class EducationManageScreen extends ConsumerWidget {
  const EducationManageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(educationManagedProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('My institutions')),
      floatingActionButton: source.hasValue
          ? FloatingActionButton.extended(
              onPressed: () async {
                final id = await _institutionEditor(context);
                if (id == null || !context.mounted) return;
                _refresh(ref, id);
                context.push('$educationManageRoot/$id');
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add institution'),
            )
          : null,
      body: AsyncValueView(
        value: source,
        onRetry: () => ref.invalidate(educationManagedProvider),
        data: (_, institutions) => institutions.isEmpty
            ? const Center(child: Text('Add your first school or institution.'))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 92),
                children: [
                  for (final item in institutions)
                    DirectoryListTile(
                      leading: item.photos.isEmpty
                          ? const EducationIcon()
                          : _Thumbnail(item.photos.first),
                      title: Text(item.name),
                      subtitle: Text(
                        [
                          item.type.label,
                          '${item.courseCount} ${item.courseCount == 1 ? 'course' : 'courses'}',
                          if (!item.active) 'Hidden',
                        ].join(' · '),
                      ),
                      onTap: () =>
                          context.push('$educationManageRoot/${item.id}'),
                    ),
                ],
              ),
      ),
    );
  }
}

class EducationManageDetailScreen extends ConsumerWidget {
  const EducationManageDetailScreen({super.key, required this.id});
  final String id;

  Future<void> _editCourse(
    BuildContext context,
    WidgetRef ref, [
    EducationCourse? course,
  ]) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => GablaFormSurface(
          child: _CourseEditor(institutionId: id, course: course),
        ),
      ),
    );
    if (saved == true && context.mounted) _refresh(ref, id);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = educationManagedDetailProvider(id);
    final data = ref.watch(provider);
    return Scaffold(
      appBar: AppBar(
        title: Text(data.valueOrNull?.name ?? 'Manage institution'),
      ),
      floatingActionButton: data.hasValue
          ? FloatingActionButton.extended(
              onPressed: () => _editCourse(context, ref),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add course'),
            )
          : null,
      body: AsyncValueView(
        value: data,
        onRetry: () => ref.invalidate(provider),
        data: (_, item) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 94),
          children: [
            DirectoryListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit institution'),
              subtitle: Text(
                item.active ? item.address : 'Hidden from Education',
              ),
              onTap: () async {
                final result = await _institutionEditor(context, item);
                if (result != null && context.mounted) _refresh(ref, id);
              },
            ),
            const SizedBox(height: 16),
            Text('Courses', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            if (item.courses.isEmpty)
              const Text('Add a course when you’re ready.'),
            for (final course in item.courses)
              DirectoryListTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(course.name),
                subtitle: Text(
                  [
                    course.costUgx == 0 ? 'Free' : formatUgx(course.costUgx),
                    ?course.duration,
                    if (!course.active) 'Hidden',
                  ].join(' · '),
                ),
                onTap: () => _editCourse(context, ref, course),
              ),
          ],
        ),
      ),
    );
  }
}

Future<String?> _institutionEditor(
  BuildContext context, [
  Institution? existing,
]) => Navigator.push<String>(
  context,
  MaterialPageRoute(
    builder: (_) => GablaFormSurface(child: _InstitutionEditor(existing)),
  ),
);

String? _optional(String text) => text.trim().isEmpty ? null : text.trim();
String? _minimum(String? value, int length, String message) =>
    (value?.trim().length ?? 0) < length ? message : null;

void _saveError(BuildContext context, Object error) {
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(
        error is ApiException
            ? error.message
            : 'Could not save changes. Try again.',
      ),
    ),
  );
}

class _InstitutionEditor extends ConsumerStatefulWidget {
  const _InstitutionEditor(this.existing);
  final Institution? existing;

  @override
  ConsumerState<_InstitutionEditor> createState() => _InstitutionEditorState();
}

class _InstitutionEditorState extends ConsumerState<_InstitutionEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _address = TextEditingController(text: widget.existing?.address);
  late final _info = TextEditingController(text: widget.existing?.info);
  late final _phone = TextEditingController(
    text: widget.existing?.contactPhone,
  );
  late final _email = TextEditingController(
    text: widget.existing?.contactEmail,
  );
  late final _photos = [...?widget.existing?.photos];
  late InstitutionType _type = widget.existing?.type ?? InstitutionType.school;
  late bool _active = widget.existing?.active ?? true;
  late RideLocation? _location =
      widget.existing?.lat == null || widget.existing?.lng == null
      ? null
      : RideLocation(
          lat: widget.existing!.lat!,
          lng: widget.existing!.lng!,
          address: widget.existing!.address,
        );
  bool _saving = false;

  @override
  void dispose() {
    for (final field in [_name, _address, _info, _phone, _email]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _pin() async {
    final place = await pickGoogleLocation(
      context,
      title: 'Institution location',
      initial: _location,
    );
    if (place == null || !mounted) return;
    setState(() {
      _location = place;
      if (_address.text.trim().isEmpty) {
        _address.text = String.fromCharCodes(place.address.runes.take(240));
      }
    });
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final id = await ref
          .read(educationRepositoryProvider)
          .saveInstitution(widget.existing?.id, {
            'name': _name.text.trim(),
            'type': _type.name,
            'address': _address.text.trim(),
            'lat': _location?.lat,
            'lng': _location?.lng,
            'info': _info.text.trim(),
            'photos': _photos,
            'contactPhone': _optional(_phone.text),
            'contactEmail': _optional(_email.text),
            'active': _active,
          });
      if (mounted) Navigator.pop(context, id);
    } catch (error) {
      if (mounted) _saveError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _EditorScaffold(
    title: widget.existing == null ? 'Add institution' : 'Edit institution',
    saving: _saving,
    onSave: _save,
    form: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Field(
            controller: _name,
            label: 'Institution name',
            maxLength: 120,
            validator: (value) =>
                _minimum(value, 2, 'Enter the institution name.'),
          ),
          DropdownButtonFormField<InstitutionType>(
            initialValue: _type,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Institution type'),
            items: [
              for (final type in InstitutionType.values)
                DropdownMenuItem(value: type, child: Text(type.label)),
            ],
            onChanged: (value) {
              if (value != null) _type = value;
            },
          ),
          const SizedBox(height: 14),
          _Field(
            controller: _info,
            label: 'About the institution',
            maxLength: 3000,
            lines: 4,
            validator: (value) =>
                _minimum(value, 5, 'Add a short description.'),
          ),
          _Field(
            controller: _address,
            label: 'Area or street address',
            maxLength: 240,
            validator: (value) =>
                _minimum(value, 2, 'Enter the institution location.'),
          ),
          Row(
            children: [
              Flexible(
                child: TextButton.icon(
                  onPressed: _pin,
                  icon: const Icon(Icons.place_outlined),
                  label: Text(
                    _location == null
                        ? 'Add map pin (optional)'
                        : 'Change map pin',
                  ),
                ),
              ),
              if (_location != null)
                IconButton(
                  tooltip: 'Remove map pin',
                  onPressed: () => setState(() => _location = null),
                  icon: const Icon(Icons.close_rounded),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Text('Gallery', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (_photos.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final photo in _photos)
                  Stack(
                    alignment: Alignment.topRight,
                    children: [
                      _Thumbnail(photo, size: 86),
                      IconButton.filled(
                        tooltip: 'Remove photo',
                        onPressed: () => setState(() => _photos.remove(photo)),
                        icon: const Icon(Icons.close, size: 16),
                      ),
                    ],
                  ),
              ],
            ),
          if (_photos.length < 12)
            Align(
              alignment: Alignment.centerLeft,
              child: MediaUploadButton(
                folder: 'education-gallery',
                label: 'Add photo',
                video: false,
                onUploaded: (photo) {
                  if (mounted &&
                      !_photos.contains(photo) &&
                      _photos.length < 12) {
                    setState(() => _photos.add(photo));
                  }
                },
              ),
            ),
          const SizedBox(height: 16),
          Text('Contacts', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          const Text('Customers can unlock these details with coins.'),
          const SizedBox(height: 10),
          _Field(
            controller: _phone,
            label: 'Phone number (optional)',
            maxLength: 24,
            keyboard: TextInputType.phone,
            validator: (value) {
              final phone = _optional(value ?? '');
              return phone == null ||
                      RegExp(r'^\+?[0-9][0-9 ().-]{6,21}[0-9]$').hasMatch(phone)
                  ? null
                  : 'Enter a valid phone number.';
            },
          ),
          _Field(
            controller: _email,
            label: 'Email (optional)',
            maxLength: 254,
            keyboard: TextInputType.emailAddress,
            validator: (value) {
              final email = _optional(value ?? '');
              return email == null ||
                      RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)
                  ? null
                  : 'Enter a valid email address.';
            },
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show in Education'),
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
        ],
      ),
    ),
  );
}

class _CourseEditor extends ConsumerStatefulWidget {
  const _CourseEditor({required this.institutionId, this.course});
  final String institutionId;
  final EducationCourse? course;

  @override
  ConsumerState<_CourseEditor> createState() => _CourseEditorState();
}

class _CourseEditorState extends ConsumerState<_CourseEditor> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.course?.name);
  late final _description = TextEditingController(
    text: widget.course?.description,
  );
  late final _cost = TextEditingController(
    text: widget.course?.costUgx.toString(),
  );
  late final _duration = TextEditingController(text: widget.course?.duration);
  late bool _active = widget.course?.active ?? true;
  bool _saving = false;

  @override
  void dispose() {
    for (final field in [_name, _description, _cost, _duration]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      await ref
          .read(educationRepositoryProvider)
          .saveCourse(widget.institutionId, widget.course?.id, {
            'name': _name.text.trim(),
            'description': _description.text.trim(),
            'costUgx': int.parse(_cost.text.trim()),
            'duration': _optional(_duration.text),
            'active': _active,
          });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) _saveError(context, error);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => _EditorScaffold(
    title: widget.course == null ? 'Add course' : 'Edit course',
    saving: _saving,
    onSave: _save,
    form: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Field(
            controller: _name,
            label: 'Course name',
            maxLength: 120,
            validator: (value) => _minimum(value, 2, 'Enter the course name.'),
          ),
          _Field(
            controller: _description,
            label: 'Course description',
            maxLength: 2500,
            lines: 4,
            validator: (value) => _minimum(value, 5, 'Describe the course.'),
          ),
          _Field(
            controller: _cost,
            label: 'Cost (UGX)',
            hint: 'Enter 0 for a free course',
            maxLength: 10,
            keyboard: TextInputType.number,
            validator: educationCostError,
          ),
          _Field(
            controller: _duration,
            label: 'Duration (optional)',
            hint: 'e.g. 12 weeks',
            maxLength: 80,
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Show on institution profile'),
            value: _active,
            onChanged: (value) => setState(() => _active = value),
          ),
        ],
      ),
    ),
  );
}

class _EditorScaffold extends StatelessWidget {
  const _EditorScaffold({
    required this.title,
    required this.saving,
    required this.onSave,
    required this.form,
  });
  final String title;
  final bool saving;
  final VoidCallback onSave;
  final Widget form;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        bottom: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(padding: const EdgeInsets.all(16), child: form),
            ),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
          child: FilledButton(
            onPressed: saving ? null : onSave,
            child: Text(saving ? 'Saving…' : 'Save'),
          ),
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({
    required this.controller,
    required this.label,
    required this.maxLength,
    this.hint,
    this.keyboard,
    this.validator,
    this.lines = 1,
  });
  final TextEditingController controller;
  final String label;
  final int maxLength, lines;
  final String? hint;
  final TextInputType? keyboard;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      controller: controller,
      maxLength: maxLength,
      maxLines: lines,
      keyboardType: keyboard,
      validator: validator,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        counterText: '',
      ),
    ),
  );
}

class _Thumbnail extends StatelessWidget {
  const _Thumbnail(this.url, {this.size = 44});
  final String url;
  final double size;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(10),
    child: SizedBox.square(dimension: size, child: EducationPhoto(url)),
  );
}
