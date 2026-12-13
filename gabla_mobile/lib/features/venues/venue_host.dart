import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../core/location/google_place_picker.dart';
import '../../core/media/media_upload_button.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../../core/widgets/directory_widgets.dart';
import '../ride/domain/ride_location.dart';
import 'venue_data.dart';
import 'venue_widgets.dart';

enum _EditKind {
  venue('venue'),
  space('space'),
  plan('package');

  const _EditKind(this.label);
  final String label;
}

void _refresh(WidgetRef ref) {
  ref.invalidate(hostVenuesProvider);
  ref.invalidate(venueDetailProvider);
  ref.invalidate(venueSearchProvider);
  ref.invalidate(venueBookingsProvider);
}

class VenueHostScreen extends ConsumerWidget {
  const VenueHostScreen({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    _EditKind kind, {
    Venue? venue,
    VenueSpace? space,
    VenuePackage? plan,
  }) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _HostForm(kind: kind, venue: venue, space: space, plan: plan),
      ),
    );
    if (saved == true && context.mounted) _refresh(ref);
  }

  Future<void> _block(
    BuildContext context,
    WidgetRef ref,
    VenueSpace space,
  ) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => _BlockForm(space: space)),
    );
    if (saved == true && context.mounted) {
      _refresh(ref);
      venueMessage(context, 'Time marked as booked outside Gabla.');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return VenuePage(
      title: 'My venues',
      actions: [
        IconButton(
          tooltip: 'Venue booking requests',
          onPressed: () => context.push('$venueHostRoot/bookings'),
          icon: const Icon(Icons.event_note_outlined),
        ),
      ],
      fab: FloatingActionButton.extended(
        heroTag: 'addVenue',
        onPressed: () => _edit(context, ref, _EditKind.venue),
        icon: const Icon(Icons.add),
        label: const Text('Add venue'),
      ),
      body: AsyncValueView(
        value: ref.watch(hostVenuesProvider),
        onRetry: () => ref.invalidate(hostVenuesProvider),
        data: (context, venues) => RefreshIndicator(
          onRefresh: () async {
            await ref.refresh(hostVenuesProvider.future).then<void>((_) {});
          },
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 92),
            children: [
              if (venues.isEmpty)
                const DirectoryPanel(
                  child: Text(
                    'Add a venue, then add its spaces and the packages customers can request.',
                  ),
                ),
              for (final venue in venues)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: DirectoryPanel(
                    child: ExpansionTile(
                      key: PageStorageKey(venue.id),
                      initiallyExpanded: venues.length == 1,
                      tilePadding: EdgeInsets.zero,
                      shape: const Border(),
                      collapsedShape: const Border(),
                      title: VenueTitle(venue.name),
                      subtitle: Text(
                        '${venue.address} · ${venue.active ? 'Published' : 'Hidden'}',
                      ),
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            TextButton(
                              onPressed: () => _edit(
                                context,
                                ref,
                                _EditKind.venue,
                                venue: venue,
                              ),
                              child: const Text('Edit venue'),
                            ),
                            FilledButton.tonalIcon(
                              onPressed: () => _edit(
                                context,
                                ref,
                                _EditKind.space,
                                venue: venue,
                              ),
                              icon: const Icon(Icons.add_rounded),
                              label: const Text('Add space'),
                            ),
                          ],
                        ),
                        if (venue.spaces.isEmpty)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 10),
                            child: Text(
                              'Add at least one space to list this venue.',
                            ),
                          ),
                        for (final space in venue.spaces)
                          Card(
                            color: Colors.white,
                            shape: directoryRowShape,
                            elevation: 0,
                            child: ExpansionTile(
                              key: PageStorageKey(space.id),
                              shape: const Border(),
                              collapsedShape: const Border(),
                              title: Text(
                                space.name,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              subtitle: Text(
                                '${space.capacity} guests · ${space.active ? venueHours(space) : 'Hidden'}',
                              ),
                              childrenPadding: const EdgeInsets.fromLTRB(
                                10,
                                0,
                                10,
                                10,
                              ),
                              children: [
                                Wrap(
                                  spacing: 6,
                                  children: [
                                    TextButton(
                                      onPressed: () => _edit(
                                        context,
                                        ref,
                                        _EditKind.space,
                                        venue: venue,
                                        space: space,
                                      ),
                                      child: const Text('Edit space'),
                                    ),
                                    TextButton(
                                      onPressed: () =>
                                          _block(context, ref, space),
                                      child: const Text('Block time'),
                                    ),
                                  ],
                                ),
                                for (final plan in space.packages)
                                  DirectoryListTile(
                                    leading: const Icon(
                                      Icons.inventory_2_outlined,
                                    ),
                                    title: Text(plan.name),
                                    subtitle: Text(
                                      '${formatUgx(plan.baseUgx)} · ${plan.active ? 'Published' : 'Hidden'}',
                                    ),
                                    trailing: const Icon(Icons.edit_outlined),
                                    onTap: () => _edit(
                                      context,
                                      ref,
                                      _EditKind.plan,
                                      space: space,
                                      plan: plan,
                                    ),
                                  ),
                                TextButton.icon(
                                  onPressed: () => _edit(
                                    context,
                                    ref,
                                    _EditKind.plan,
                                    space: space,
                                  ),
                                  icon: const Icon(Icons.add_rounded),
                                  label: const Text('Add package'),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HostForm extends ConsumerStatefulWidget {
  const _HostForm({required this.kind, this.venue, this.space, this.plan});
  final _EditKind kind;
  final Venue? venue;
  final VenueSpace? space;
  final VenuePackage? plan;

  @override
  ConsumerState<_HostForm> createState() => _HostFormState();
}

class _HostFormState extends ConsumerState<_HostForm> {
  late final _record = switch (widget.kind) {
    _EditKind.venue => (
      id: widget.venue?.id,
      name: widget.venue?.name,
      info: widget.venue?.info,
      active: widget.venue?.active,
      photos: widget.venue?.photos,
    ),
    _EditKind.space => (
      id: widget.space?.id,
      name: widget.space?.name,
      info: widget.space?.info,
      active: widget.space?.active,
      photos: widget.space?.photos,
    ),
    _EditKind.plan => (
      id: widget.plan?.id,
      name: widget.plan?.name,
      info: widget.plan?.info,
      active: widget.plan?.active,
      photos: null as List<String>?,
    ),
  };
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: _record.name);
  late final _info = TextEditingController(text: _record.info);
  late final _address = TextEditingController(text: widget.venue?.address);
  late final _contact = TextEditingController(text: widget.venue?.contactPhone);
  late final _capacity = TextEditingController(
    text: widget.space?.capacity.toString(),
  );
  late final _basePrice = TextEditingController(
    text: widget.plan?.baseUgx.toString(),
  );
  late final _amenities = TextEditingController(
    text: widget.space?.amenities.join(', '),
  );
  late final _photos = [...?_record.photos];
  late final _weekdays = <int>{
    ...widget.space?.weekdays ?? [0, 1, 2, 3, 4, 5, 6],
  };
  late final _extras = [...?widget.plan?.extras];
  late bool _active = _record.active ?? true;
  late int _open = widget.space?.opensMinute ?? 480;
  late int _close = widget.space?.closesMinute ?? 1320;
  late RideLocation? _location = widget.venue == null
      ? null
      : RideLocation(
          lat: widget.venue!.lat,
          lng: widget.venue!.lng,
          address: widget.venue!.address,
        );
  bool _saving = false;

  @override
  void dispose() {
    for (final controller in [
      _name,
      _info,
      _address,
      _contact,
      _capacity,
      _basePrice,
      _amenities,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _locationPicker() async {
    final place = await pickGoogleLocation(
      context,
      title: 'Venue location',
      initial: _location,
    );
    if (!mounted || place == null) return;
    setState(() {
      _location = place;
      _address.text = place.address;
    });
  }

  Future<void> _hours(bool opening) async {
    final value = opening ? _open : _close;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: value ~/ 60, minute: value % 60),
    );
    if (!mounted || time == null) return;
    setState(() {
      final minute = time.hour * 60 + time.minute;
      if (opening) {
        _open = minute;
      } else {
        _close = minute;
      }
    });
  }

  Future<void> _editExtra([int? index]) async {
    final result = await Navigator.push<VenueExtra>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            _ExtraForm(extra: index == null ? null : _extras[index]),
      ),
    );
    if (!mounted || result == null) return;
    setState(() {
      if (index == null) {
        _extras.add(result);
      } else {
        _extras[index] = result;
      }
    });
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final location = _location;
    final amenities = _amenities.text
        .split(',')
        .map((name) => name.trim())
        .where((name) => name.isNotEmpty)
        .toSet();
    if (widget.kind == _EditKind.venue &&
        (location == null || _photos.isEmpty)) {
      return venueMessage(
        context,
        'Choose the venue location and add at least one photo.',
      );
    }
    if (widget.kind == _EditKind.space && _weekdays.isEmpty) {
      return venueMessage(context, 'Choose at least one available day.');
    }
    if (widget.kind == _EditKind.space &&
        (amenities.length > 20 || amenities.any((name) => name.length > 64))) {
      return venueMessage(
        context,
        'Use up to 20 amenities of 64 characters each.',
      );
    }
    final data = <String, dynamic>{
      'name': _name.text.trim(),
      'info': _info.text.trim(),
      'active': _active,
    };
    final String path;
    switch (widget.kind) {
      case _EditKind.venue:
        path = 'sites';
        data.addAll({
          'lat': location!.lat,
          'lng': location.lng,
          'address': _address.text.trim(),
          'photos': _photos,
          'contactPhone': _contact.text.trim().isEmpty
              ? null
              : _contact.text.trim(),
        });
      case _EditKind.space:
        path = 'sites/${widget.venue!.id}/spaces';
        data.addAll({
          'capacity': int.parse(_capacity.text.trim()),
          'amenities': amenities.toList(),
          'photos': _photos,
          'weekdays': _weekdays.toList()..sort(),
          'opensMinute': _open,
          'closesMinute': _close,
        });
      case _EditKind.plan:
        path = 'spaces/${widget.space!.id}/packages';
        data.addAll({
          'baseUgx': int.parse(_basePrice.text.trim()),
          'extras': _extras.map((extra) => extra.toJson()).toList(),
        });
    }
    setState(() => _saving = true);
    try {
      await ref.read(venueRepositoryProvider).save(path, _record.id, data);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) venueMessage(context, venueError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _time(int minute) =>
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60).format(context);

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    return VenuePage(
      title: '${_record.id == null ? 'Add' : 'Edit'} ${kind.label}',
      body: AbsorbPointer(
        absorbing: _saving,
        child: Form(
          key: _form,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextFormField(
                controller: _name,
                maxLength: 100,
                decoration: InputDecoration(
                  labelText:
                      '${kind.label[0].toUpperCase()}${kind.label.substring(1)} name',
                ),
                validator: (value) =>
                    (value?.trim().length ?? 0) >= 2 ? null : 'Enter a name.',
              ),
              TextFormField(
                controller: _info,
                maxLines: 3,
                maxLength: kind == _EditKind.venue ? 3000 : 2500,
                decoration: InputDecoration(
                  labelText: kind == _EditKind.venue
                      ? 'About the venue'
                      : 'Description (optional)',
                ),
                validator: (value) =>
                    kind == _EditKind.venue && (value?.trim().length ?? 0) < 5
                    ? 'Tell customers about the venue.'
                    : null,
              ),
              if (kind == _EditKind.venue) ...[
                DirectoryListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: Text(_location?.address ?? 'Choose location'),
                  onTap: _locationPicker,
                ),
                TextFormField(
                  controller: _address,
                  maxLength: 240,
                  decoration: const InputDecoration(
                    labelText: 'Display address',
                  ),
                  validator: (value) => (value?.trim().length ?? 0) >= 2
                      ? null
                      : 'Enter a display address.',
                ),
                TextFormField(
                  controller: _contact,
                  keyboardType: TextInputType.phone,
                  decoration: const InputDecoration(
                    labelText: 'Phone number (optional)',
                    helperText: 'Customers can unlock this number with coins.',
                  ),
                  validator: (value) {
                    final phone = value?.trim() ?? '';
                    return phone.isEmpty ||
                            RegExp(
                              r'^\+?[0-9][0-9 ().-]{6,21}[0-9]$',
                            ).hasMatch(phone)
                        ? null
                        : 'Enter a valid phone number.';
                  },
                ),
              ],
              if (kind == _EditKind.space) ...[
                _NumberField(
                  controller: _capacity,
                  label: 'Guest capacity',
                  max: 5000,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _amenities,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Amenities',
                    hintText: 'Chairs, tables, cafeteria, parking',
                  ),
                ),
                const SizedBox(height: 16),
                const VenueTitle('Weekly availability'),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (var i = 0; i < 7; i++)
                      FilterChip(
                        label: Text(
                          const [
                            'Mon',
                            'Tue',
                            'Wed',
                            'Thu',
                            'Fri',
                            'Sat',
                            'Sun',
                          ][i],
                        ),
                        selected: _weekdays.contains((i + 1) % 7),
                        onSelected: (selected) => setState(() {
                          final day = (i + 1) % 7;
                          if (selected) {
                            _weekdays.add(day);
                          } else {
                            _weekdays.remove(day);
                          }
                        }),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                DirectoryListTile(
                  leading: const Icon(Icons.schedule_outlined),
                  title: const Text('Opens'),
                  subtitle: Text(_time(_open)),
                  onTap: () => _hours(true),
                ),
                DirectoryListTile(
                  leading: const Icon(Icons.schedule_outlined),
                  title: const Text('Closes'),
                  subtitle: Text(
                    '${_time(_close)}${_close <= _open ? ' next day' : ''}',
                  ),
                  onTap: () => _hours(false),
                ),
                const Text(
                  'The same hours apply to each selected day in Kampala time.',
                ),
              ],
              if (kind != _EditKind.plan) ...[
                const SizedBox(height: 16),
                VenueTitle(
                  kind == _EditKind.venue ? 'Venue gallery' : 'Space photos',
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final photo in _photos)
                      SizedBox.square(
                        dimension: 90,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(10),
                              child: VenuePhoto(photo),
                            ),
                            Align(
                              alignment: Alignment.topRight,
                              child: IconButton.filled(
                                tooltip: 'Remove photo',
                                iconSize: 17,
                                onPressed: () =>
                                    setState(() => _photos.remove(photo)),
                                icon: const Icon(Icons.close),
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
                if (_photos.length < 12)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: MediaUploadButton(
                      label: 'Add photo',
                      video: false,
                      onUploaded: (url) {
                        if (mounted &&
                            !_photos.contains(url) &&
                            _photos.length < 12) {
                          setState(() => _photos.add(url));
                        }
                      },
                    ),
                  ),
              ],
              if (kind == _EditKind.plan) ...[
                _NumberField(
                  controller: _basePrice,
                  label: 'Venue hire price in UGX',
                  max: 1000000000,
                ),
                const SizedBox(height: 16),
                const VenueTitle('Optional extras'),
                const SizedBox(height: 6),
                const Text(
                  'Customers can remove extras before they send a booking request.',
                ),
                const SizedBox(height: 8),
                for (final (index, extra) in _extras.indexed)
                  DirectoryListTile(
                    title: Text(extra.label),
                    subtitle: Text(
                      '${formatUgx(extra.price)}${extra.perGuest ? ' per guest' : ''}',
                    ),
                    onTap: () => _editExtra(index),
                    trailing: IconButton(
                      tooltip: 'Remove ${extra.label}',
                      onPressed: () => setState(() => _extras.removeAt(index)),
                      icon: const Icon(Icons.close),
                    ),
                  ),
                if (_extras.length < 20)
                  TextButton.icon(
                    onPressed: _editExtra,
                    icon: const Icon(Icons.add),
                    label: const Text('Add catering, music or another extra'),
                  ),
              ],
              const SizedBox(height: 12),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text('Publish this ${kind.label}'),
                value: _active,
                onChanged: (value) => setState(() => _active = value),
              ),
            ],
          ),
        ),
      ),
      footer: FilledButton(
        onPressed: _saving ? null : _save,
        child: Text(_saving ? 'Saving…' : 'Save ${kind.label}'),
      ),
    );
  }
}

class _NumberField extends StatelessWidget {
  const _NumberField({
    required this.controller,
    required this.label,
    required this.max,
    this.min = 1,
  });
  final TextEditingController controller;
  final String label;
  final int min, max;

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: TextInputType.number,
    decoration: InputDecoration(labelText: label),
    validator: (value) {
      final number = int.tryParse(value?.trim() ?? '');
      return number != null && number >= min && number <= max
          ? null
          : 'Enter a value between $min and $max.';
    },
  );
}

class _ExtraForm extends StatefulWidget {
  const _ExtraForm({this.extra});
  final VenueExtra? extra;

  @override
  State<_ExtraForm> createState() => _ExtraFormState();
}

class _ExtraFormState extends State<_ExtraForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.extra?.label);
  late final _price = TextEditingController(
    text: widget.extra?.price.toString(),
  );
  late bool _perGuest = widget.extra?.perGuest ?? false;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => VenuePage(
    title: widget.extra == null ? 'Add extra' : 'Edit extra',
    body: Form(
      key: _form,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            controller: _name,
            maxLength: 80,
            decoration: const InputDecoration(
              labelText: 'Name',
              hintText: 'e.g. Catering',
            ),
            validator: (value) =>
                (value?.trim().length ?? 0) >= 2 ? null : 'Enter a name.',
          ),
          _NumberField(
            controller: _price,
            label: 'Price in UGX',
            min: 0,
            max: 1000000000,
          ),
          SwitchListTile(
            title: const Text('Charge per guest'),
            value: _perGuest,
            onChanged: (value) => setState(() => _perGuest = value),
          ),
        ],
      ),
    ),
    footer: FilledButton(
      onPressed: () {
        if (!_form.currentState!.validate()) return;
        Navigator.pop(
          context,
          VenueExtra(
            id: widget.extra?.id ?? const Uuid().v4(),
            label: _name.text.trim(),
            price: int.parse(_price.text.trim()),
            perGuest: _perGuest,
          ),
        );
      },
      child: const Text('Save extra'),
    ),
  );
}

class _BlockForm extends ConsumerStatefulWidget {
  const _BlockForm({required this.space});
  final VenueSpace space;

  @override
  ConsumerState<_BlockForm> createState() => _BlockFormState();
}

class _BlockFormState extends ConsumerState<_BlockForm> {
  DateTime? _start, _end;
  final _note = TextEditingController();
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final error = venueRangeError(_start, _end, allowStarted: true);
    if (error != null) return venueMessage(context, error);
    setState(() => _saving = true);
    try {
      await ref.read(venueRepositoryProvider).block(widget.space.id, {
        ...venueWindowQuery((startsAt: _start!, endsAt: _end!)),
        'note': _note.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) venueMessage(context, venueError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => VenuePage(
    title: 'Block booked time',
    body: AbsorbPointer(
      absorbing: _saving,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          VenueTitle(widget.space.name),
          const SizedBox(height: 6),
          const Text(
            'Keep this time unavailable when the space was booked outside Gabla.',
          ),
          const SizedBox(height: 14),
          VenueDates(
            start: _start,
            end: _end,
            onStart: (value) => setState(() {
              _start = value;
              if (_end == null || !_end!.isAfter(value)) {
                _end = value.add(const Duration(hours: 4));
              }
            }),
            onEnd: (value) => setState(() => _end = value),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _note,
            maxLines: 3,
            maxLength: 600,
            decoration: const InputDecoration(
              labelText: 'Private note (optional)',
            ),
          ),
        ],
      ),
    ),
    footer: FilledButton(
      onPressed: _saving ? null : _save,
      child: Text(_saving ? 'Saving…' : 'Mark as booked'),
    ),
  );
}
