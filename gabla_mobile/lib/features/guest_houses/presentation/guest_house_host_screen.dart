import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart' as maps;
import '../../../core/widgets/directory_widgets.dart';

import '../../../core/media/media_upload_button.dart';
import '../../../core/theme/form_style.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../nearby/presentation/nearby_map.dart'
    show googleMapsConfiguredProvider;
import '../../ride/data/device_location_service.dart';
import '../application/guest_house_providers.dart';
import '../domain/guest_house.dart';
import 'stay_widgets.dart';

class GuestHouseHostScreen extends ConsumerWidget {
  const GuestHouseHostScreen({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref, {
    StaySite? site,
    StayRoom? room,
    bool editingRoom = false,
  }) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => GablaFormSurface(
          child: editingRoom
              ? _RoomForm(site: site!, room: room)
              : _SiteForm(site: site),
        ),
      ),
    );
    if (saved == true && context.mounted) {
      ref.invalidate(hostGuestHouseSitesProvider);
      if (site != null) ref.invalidate(guestHouseDetailsProvider(site.id));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sites = ref.watch(hostGuestHouseSitesProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('My guest houses'),
        actions: [
          IconButton(
            tooltip: 'Booking requests',
            icon: const Icon(Icons.event_note_outlined),
            onPressed: () => context.push('$stayHostRoot/bookings'),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, ref),
        icon: const Icon(Icons.add_rounded),
        label: const Text('Add site'),
      ),
      body: AsyncValueView(
        value: sites,
        onRetry: () => ref.invalidate(hostGuestHouseSitesProvider),
        data: (context, properties) => RefreshIndicator(
          onRefresh: () async =>
              ref.refresh(hostGuestHouseSitesProvider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
            children: [
              if (properties.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: Text(
                    'Add your first site, then add the rooms guests can request.',
                  ),
                ),
              for (final site in properties)
                Card.filled(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: ExpansionTile(
                    key: PageStorageKey(site.id),
                    initiallyExpanded: properties.length == 1,
                    leading: const Icon(Icons.night_shelter_outlined),
                    title: Text(
                      site.name,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: Text(
                      '${site.address} · ${site.rooms.length} rooms',
                    ),
                    childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          TextButton(
                            onPressed: () => _edit(context, ref, site: site),
                            child: const Text('Edit site'),
                          ),
                          TextButton.icon(
                            onPressed: () => _edit(
                              context,
                              ref,
                              site: site,
                              editingRoom: true,
                            ),
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Add room'),
                          ),
                        ],
                      ),
                      for (final room in site.rooms)
                        DirectoryListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 4,
                          ),
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: SizedBox(
                              width: 52,
                              height: 44,
                              child: StayPhoto(url: room.photos.firstOrNull),
                            ),
                          ),
                          title: Text(room.name),
                          subtitle: Text(
                            '${room.roomType} · ${room.capacity} guests${room.active ? '' : ' · Paused'}',
                          ),
                          trailing: const Icon(Icons.edit_outlined),
                          onTap: () => _edit(
                            context,
                            ref,
                            site: site,
                            room: room,
                            editingRoom: true,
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

class _SiteForm extends ConsumerStatefulWidget {
  const _SiteForm({this.site});
  final StaySite? site;

  @override
  ConsumerState<_SiteForm> createState() => _SiteFormState();
}

class _SiteFormState extends ConsumerState<_SiteForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.site?.name);
  late final _address = TextEditingController(text: widget.site?.address);
  late final _description = TextEditingController(
    text: widget.site?.description,
  );
  late final _rules = TextEditingController(text: widget.site?.rules);
  late double? _lat = widget.site?.lat, _lng = widget.site?.lng;
  bool _busy = false, _locating = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [_name, _address, _description, _rules]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _error = null;
    });
    try {
      final position = await const DeviceLocationService().currentLocation();
      if (!mounted) return;
      setState(() {
        _lat = position.lat;
        _lng = position.lng;
        if (_address.text.trim().isEmpty && position.address.isNotEmpty) {
          _address.text = position.address;
        }
      });
    } catch (_) {
      if (mounted) {
        setState(
          () => _error =
              'Location unavailable. Check location permissions and try again.',
        );
      }
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _pickMap() async {
    var selected = _lat != null && _lng != null
        ? maps.LatLng(_lat!, _lng!)
        : null;
    final point = await Navigator.push<maps.LatLng>(
      context,
      MaterialPageRoute(
        builder: (context) => StatefulBuilder(
          builder: (context, setMapState) => Scaffold(
            appBar: AppBar(title: const Text('Choose site location')),
            body: maps.GoogleMap(
              initialCameraPosition: maps.CameraPosition(
                target: selected ?? const maps.LatLng(.3476, 32.5825),
                zoom: 13,
              ),
              markers: {
                if (selected != null)
                  maps.Marker(
                    markerId: const maps.MarkerId('site'),
                    position: selected!,
                  ),
              },
              onTap: (point) => setMapState(() => selected = point),
            ),
            bottomNavigationBar: SafeArea(
              minimum: const EdgeInsets.all(12),
              child: FilledButton(
                onPressed: selected == null
                    ? null
                    : () => Navigator.pop(context, selected),
                child: Text(
                  selected == null
                      ? 'Tap the map to place a pin'
                      : 'Use this location',
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (mounted && point != null) {
      setState(() {
        _lat = point.latitude;
        _lng = point.longitude;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_lat == null || _lng == null) {
      setState(() => _error = 'Set the site location using GPS or the map.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(guestHouseRepositoryProvider).saveSite(widget.site?.id, {
        'name': _name.text.trim(),
        'address': _address.text.trim(),
        'lat': _lat,
        'lng': _lng,
        'description': _description.text.trim(),
        'rules': _rules.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = stayError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: widget.site == null
        ? 'Add guest house site'
        : 'Edit guest house site',
    form: _form,
    busy: _busy || _locating,
    error: _error,
    save: _save,
    fields: [
      _field(
        _name,
        'Site name',
        'e.g. Acacia Guest House',
        required: true,
        max: 100,
      ),
      _field(
        _address,
        'Address or neighbourhood',
        'e.g. Ntinda, Kampala',
        required: true,
        max: 240,
      ),
      OutlinedButton.icon(
        onPressed: _locating || _busy ? null : _locate,
        icon: Icon(
          _lat == null ? Icons.my_location : Icons.check_circle_outline,
        ),
        label: Text(
          _locating
              ? 'Getting location…'
              : _lat == null
              ? 'Use current location'
              : 'Location saved · update',
        ),
      ),
      if (ref.watch(googleMapsConfiguredProvider).valueOrNull == true)
        OutlinedButton.icon(
          onPressed: _locating || _busy ? null : _pickMap,
          icon: const Icon(Icons.map_outlined),
          label: const Text('Choose on map'),
        ),
      _field(
        _description,
        'About the site',
        'What should guests know before arriving?',
        max: 2500,
        lines: 3,
      ),
      _field(
        _rules,
        'Site rules',
        'Check-in, quiet hours, smoking or visitor rules',
        max: 2500,
        lines: 4,
      ),
      const Text('These rules apply to every room at this site.'),
    ],
  );
}

class _RoomForm extends ConsumerStatefulWidget {
  const _RoomForm({required this.site, this.room});
  final StaySite site;
  final StayRoom? room;

  @override
  ConsumerState<_RoomForm> createState() => _RoomFormState();
}

class _RoomFormState extends ConsumerState<_RoomForm> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.room?.name);
  late final _capacity = TextEditingController(
    text: '${widget.room?.capacity ?? 2}',
  );
  late final _description = TextEditingController(
    text: widget.room?.description,
  );
  late final _hourly = TextEditingController(
    text: widget.room?.hourlyRate?.toString(),
  );
  late final _daily = TextEditingController(
    text: widget.room?.dailyRate?.toString(),
  );
  late String _type = widget.room?.roomType ?? 'Double';
  late final _amenities = {...?widget.room?.amenities};
  late final _photos = [...?widget.room?.photos];
  late DateTime? _from = widget.room?.availableFrom,
      _until = widget.room?.availableUntil;
  late bool _active = widget.room?.active ?? true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final controller in [
      _name,
      _capacity,
      _description,
      _hourly,
      _daily,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final hourly = int.tryParse(_hourly.text.trim());
    final daily = int.tryParse(_daily.text.trim());
    if (hourly == null && daily == null) {
      setState(() => _error = 'Set at least one rate.');
      return;
    }
    if (_photos.isEmpty) {
      setState(() => _error = 'Add at least one room photo.');
      return;
    }
    if (_from != null && _until != null && !_until!.isAfter(_from!)) {
      setState(() => _error = 'The availability end must be after the start.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(guestHouseRepositoryProvider)
          .saveRoom(widget.site.id, widget.room?.id, {
            'name': _name.text.trim(),
            'roomType': _type,
            'capacity': int.parse(_capacity.text.trim()),
            'description': _description.text.trim(),
            'amenities': _amenities.toList(),
            'photos': List.of(_photos),
            'hourlyRate': hourly,
            'dailyRate': daily,
            'active': _active,
            'availableFrom': _from?.toUtc().toIso8601String(),
            'availableUntil': _until?.toUtc().toIso8601String(),
          });
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = stayError(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => _FormPage(
    title: widget.room == null ? 'Add room' : 'Edit room',
    form: _form,
    busy: _busy,
    error: _error,
    save: _save,
    fields: [
      _field(
        _name,
        'Room name',
        'e.g. Garden double',
        required: true,
        max: 100,
      ),
      DropdownButtonFormField<String>(
        initialValue: _type,
        decoration: const InputDecoration(labelText: 'Room type'),
        items: [
          for (final type in stayRoomTypes)
            DropdownMenuItem(value: type, child: Text(type)),
        ],
        onChanged: (value) => setState(() => _type = value!),
      ),
      _number(_capacity, 'Maximum guests', limit: 30, optional: false),
      _field(
        _description,
        'Room details',
        'Beds, bathroom or accessibility details',
        max: 1500,
        lines: 3,
      ),
      const StaySectionTitle('Room amenities'),
      Wrap(
        spacing: 8,
        runSpacing: 5,
        children: [
          for (final amenity in {...stayAmenities, ..._amenities})
            FilterChip(
              label: Text(amenity),
              selected: _amenities.contains(amenity),
              onSelected: (value) => setState(
                () => value
                    ? _amenities.add(amenity)
                    : _amenities.remove(amenity),
              ),
            ),
        ],
      ),
      const StaySectionTitle('Rates in UGX'),
      _number(_hourly, 'Hourly rate', limit: 10000000),
      _number(_daily, 'Daily rate', limit: 10000000),
      const StaySectionTitle('Availability'),
      const Text(
        'Dates are optional. Leaving the end empty keeps the room open for future stays.',
      ),
      StayDateField(
        label: 'Available from',
        value: _from,
        clearable: true,
        onSelected: (value) => setState(() => _from = value),
      ),
      StayDateField(
        label: 'Available until',
        value: _until,
        earliest: _from,
        clearable: true,
        onSelected: (value) => setState(() => _until = value),
      ),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Accept new booking requests'),
        value: _active,
        onChanged: (value) => setState(() => _active = value),
      ),
      const StaySectionTitle('Room photos'),
      for (var i = 0; i < _photos.length; i++)
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: SizedBox(width: 70, child: StayPhoto(url: _photos[i])),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(i == 0 ? 'Cover photo' : 'Photo ${i + 1}')),
            IconButton(
              onPressed: _busy
                  ? null
                  : () => setState(() => _photos.removeAt(i)),
              tooltip: 'Remove photo ${i + 1}',
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      if (_photos.length < 12 && !_busy)
        MediaUploadButton(
          video: false,
          label: 'Add room photo',
          onUploaded: (url) {
            if (_photos.length < 12 && !_photos.contains(url)) {
              setState(() => _photos.add(url));
            }
          },
        ),
      if (widget.site.rules.isNotEmpty)
        Text('Site rules apply to this room.\n${widget.site.rules}'),
    ],
  );
}

Widget _field(
  TextEditingController controller,
  String label,
  String hint, {
  bool required = false,
  required int max,
  int lines = 1,
}) => TextFormField(
  controller: controller,
  maxLines: lines,
  maxLength: max,
  decoration: InputDecoration(
    labelText: label,
    hintText: hint,
    counterText: '',
  ),
  validator: (value) =>
      required && (value?.trim().length ?? 0) < 2 ? 'Enter $label.' : null,
);

Widget _number(
  TextEditingController controller,
  String label, {
  required int limit,
  bool optional = true,
}) => TextFormField(
  controller: controller,
  keyboardType: TextInputType.number,
  decoration: InputDecoration(
    labelText: label,
    hintText: optional ? 'Optional' : null,
  ),
  validator: (value) {
    final input = value?.trim() ?? '';
    if (optional && input.isEmpty) return null;
    final number = int.tryParse(input);
    return number == null || number < 1 || number > limit
        ? 'Enter a number from 1 to $limit.'
        : null;
  },
);

class _FormPage extends StatelessWidget {
  const _FormPage({
    required this.title,
    required this.form,
    required this.busy,
    required this.error,
    required this.save,
    required this.fields,
  });
  final String title;
  final GlobalKey<FormState> form;
  final bool busy;
  final String? error;
  final VoidCallback save;
  final List<Widget> fields;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: SafeArea(
      child: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            for (final field in fields)
              Padding(padding: const EdgeInsets.only(bottom: 14), child: field),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            FilledButton(
              onPressed: busy ? null : save,
              child: Text(busy ? 'Please wait…' : 'Save changes'),
            ),
          ],
        ),
      ),
    ),
  );
}
