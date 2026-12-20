import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/location/google_place_picker.dart';
import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../../core/widgets/directory_widgets.dart';
import '../ride/domain/ride_location.dart';
import 'venue_data.dart';
import 'venue_widgets.dart';

typedef _Filters = ({
  RideLocation? near,
  double radius,
  VenueWindow? window,
  int? guests,
  int? min,
  int? max,
});
const _empty = (
  near: null,
  radius: 20.0,
  window: null,
  guests: null,
  min: null,
  max: null,
);

class VenueBrowseScreen extends ConsumerStatefulWidget {
  const VenueBrowseScreen({super.key});

  @override
  ConsumerState<VenueBrowseScreen> createState() => _VenueBrowseScreenState();
}

class _VenueBrowseScreenState extends ConsumerState<VenueBrowseScreen> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  _Filters _filters = _empty;
  Timer? _debounce;
  String _text = '';
  int _page = 1;

  @override
  void dispose() {
    _debounce?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _search(String text) {
    _debounce?.cancel();
    setState(() {
      _text = text.trim();
      _page = 1;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _editFilters() async {
    FocusScope.of(context).unfocus();
    final filters = await Navigator.of(context).push<_Filters>(
      MaterialPageRoute(builder: (_) => _VenueFilters(initial: _filters)),
    );
    if (filters == null || !mounted) return;
    setState(() {
      _filters = filters;
      _page = 1;
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final filter = _filters;
    final source = venueSearchProvider((
      text: _text,
      page: _page,
      lat: filter.near?.lat,
      lng: filter.near?.lng,
      radius: filter.radius,
      guests: filter.guests,
      minPrice: filter.min,
      maxPrice: filter.max,
      window: filter.window,
    ));
    final filtersApplied =
        filter.near != null ||
        filter.window != null ||
        filter.guests != null ||
        filter.min != null ||
        filter.max != null;

    return VenuePage(
      title: 'Venues',
      actions: [
        IconButton(
          tooltip: 'My venue bookings',
          onPressed: () => context.push('$venueRoot/bookings'),
          icon: const Icon(Icons.event_note_outlined),
        ),
      ],
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 5, 16, 12),
            child: DirectorySearch(
              controller: _input,
              hint: 'Search venues or locations',
              maxLength: 120,
              onChanged: (value) {
                setState(() {});
                _debounce?.cancel();
                _debounce = Timer(
                  const Duration(milliseconds: 300),
                  () => _search(value),
                );
              },
              onSubmitted: _search,
              onClear: () {
                _input.clear();
                _search('');
              },
              trailing: Padding(
                padding: const EdgeInsets.all(5),
                child: IconButton(
                  tooltip: 'Filter venues',
                  onPressed: _editFilters,
                  style: IconButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: filtersApplied
                        ? venueAccent
                        : directoryInk,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  icon: const Icon(Icons.tune_rounded, size: 20),
                ),
              ),
            ),
          ),
          if (filtersApplied)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Wrap(
                spacing: 8,
                children: [
                  if (filter.near != null)
                    ActionChip(
                      onPressed: _editFilters,
                      avatar: const Icon(Icons.place_outlined, size: 16),
                      label: Text('Within ${filter.radius.round()} km'),
                    ),
                  if (filter.window case final window?)
                    ActionChip(
                      onPressed: _editFilters,
                      label: Text('Available · ${venueTime(window.startsAt)}'),
                    ),
                  if (filter.guests != null)
                    ActionChip(
                      onPressed: _editFilters,
                      label: Text('${filter.guests} guests'),
                    ),
                  if (filter.min != null || filter.max != null)
                    ActionChip(
                      onPressed: _editFilters,
                      label: const Text('Price range'),
                    ),
                ],
              ),
            ),
          Expanded(
            child: AsyncValueView(
              value: ref.watch(source),
              onRetry: () => ref.invalidate(source),
              data: (context, data) => RefreshIndicator(
                onRefresh: () async {
                  await ref.refresh(source.future).then<void>((_) {});
                },
                child: ListView(
                  controller: _scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    if (filter.near != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Text(
                          'Near ${filter.near!.address}',
                          style: const TextStyle(color: directoryMuted),
                        ),
                      ),
                    if (data.items.isEmpty)
                      DirectoryPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const VenueTitle('No venues found'),
                            const SizedBox(height: 6),
                            Text(
                              filtersApplied || _text.isNotEmpty
                                  ? 'Try another location, price range or event time.'
                                  : 'Venues will appear here when providers publish a space and package.',
                            ),
                            if (filtersApplied)
                              TextButton(
                                onPressed: _editFilters,
                                child: const Text('Adjust filters'),
                              ),
                          ],
                        ),
                      ),
                    for (final item in data.items)
                      _VenueCard(
                        item: item,
                        onTap: () => context.push(
                          Uri(
                            path: '$venueRoot/site/${item.id}',
                            queryParameters: venueWindowQuery(filter.window),
                          ).toString(),
                        ),
                      ),
                    VenuePager(
                      page: _page,
                      more: _page * 16 < data.total,
                      onPage: (page) {
                        setState(() => _page = page);
                        if (_scroll.hasClients) _scroll.jumpTo(0);
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _VenueCard extends StatelessWidget {
  const _VenueCard({required this.item, required this.onTap});
  final VenueResult item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Material(
      color: Colors.white,
      shape: directoryRowShape,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AspectRatio(aspectRatio: 2, child: VenuePhoto(item.photo)),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  VenueTitle(item.name),
                  const SizedBox(height: 4),
                  Text(
                    [
                      item.address,
                      if (item.distanceKm case final km?)
                        '${km.toStringAsFixed(1)} km',
                    ].join(' · '),
                    style: const TextStyle(color: directoryMuted),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 12,
                    runSpacing: 6,
                    children: [
                      Text(
                        'From ${formatUgx(item.fromUgx)}',
                        style: const TextStyle(
                          color: venueAccent,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text('Up to ${item.capacity} guests'),
                      Text(
                        '${item.spaceCount} ${item.spaceCount == 1 ? 'space' : 'spaces'}',
                      ),
                    ],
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

class _VenueFilters extends StatefulWidget {
  const _VenueFilters({required this.initial});
  final _Filters initial;

  @override
  State<_VenueFilters> createState() => _VenueFiltersState();
}

class _VenueFiltersState extends State<_VenueFilters> {
  late RideLocation? _near = widget.initial.near;
  late double _radius = widget.initial.radius;
  late DateTime? _start = widget.initial.window?.startsAt;
  late DateTime? _end = widget.initial.window?.endsAt;
  late final _guests = TextEditingController(
    text: widget.initial.guests?.toString(),
  );
  late final _min = TextEditingController(text: widget.initial.min?.toString());
  late final _max = TextEditingController(text: widget.initial.max?.toString());

  @override
  void dispose() {
    _guests.dispose();
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  void _apply() {
    final guests = int.tryParse(_guests.text.trim());
    final min = int.tryParse(_min.text.trim());
    final max = int.tryParse(_max.text.trim());
    final rangeError = _start == null && _end == null
        ? null
        : venueRangeError(_start, _end);
    if (rangeError != null) return venueMessage(context, rangeError);
    if (_guests.text.trim().isNotEmpty &&
        (guests == null || guests < 1 || guests > 5000)) {
      return venueMessage(context, 'Enter a guest count between 1 and 5,000.');
    }
    if ((_min.text.trim().isNotEmpty &&
            (min == null || min < 0 || min > 1000000000)) ||
        (_max.text.trim().isNotEmpty &&
            (max == null || max < 0 || max > 1000000000)) ||
        (min != null && max != null && min > max)) {
      return venueMessage(
        context,
        'Enter a valid minimum and maximum package price.',
      );
    }
    Navigator.pop<_Filters>(context, (
      near: _near,
      radius: _radius,
      guests: guests,
      min: min,
      max: max,
      window: _start == null ? null : (startsAt: _start!, endsAt: _end!),
    ));
  }

  @override
  Widget build(BuildContext context) => VenuePage(
    title: 'Filter venues',
    actions: [
      TextButton(
        onPressed: () => Navigator.pop<_Filters>(context, _empty),
        child: const Text('Clear all'),
      ),
    ],
    footer: FilledButton(onPressed: _apply, child: const Text('Show venues')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const VenueTitle('Location'),
        const SizedBox(height: 8),
        DirectoryListTile(
          leading: const Icon(Icons.place_outlined),
          title: Text(_near?.address ?? 'Choose an area'),
          subtitle: const Text('Search within a radius of a place'),
          trailing: _near == null
              ? null
              : IconButton(
                  tooltip: 'Clear location',
                  onPressed: () => setState(() => _near = null),
                  icon: const Icon(Icons.close_rounded),
                ),
          onTap: () async {
            final place = await pickGoogleLocation(
              context,
              title: 'Search around',
              initial: _near,
            );
            if (mounted && place != null) setState(() => _near = place);
          },
        ),
        if (_near != null) ...[
          Text('Radius · ${_radius.round()} km'),
          Slider(
            value: _radius,
            min: 1,
            max: 100,
            divisions: 99,
            onChanged: (value) => setState(() => _radius = value),
          ),
        ],
        const SizedBox(height: 12),
        const VenueTitle('Availability'),
        const SizedBox(height: 8),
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
        if (_start != null || _end != null)
          TextButton(
            onPressed: () => setState(() {
              _start = null;
              _end = null;
            }),
            child: const Text('Clear event time'),
          ),
        const SizedBox(height: 18),
        TextField(
          controller: _guests,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Number of guests'),
        ),
        const SizedBox(height: 18),
        const VenueTitle('Package price'),
        const SizedBox(height: 6),
        const Text('Filters use the venue hire price before optional extras.'),
        const SizedBox(height: 10),
        TextField(
          controller: _min,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Minimum price in UGX'),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _max,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Maximum price in UGX'),
        ),
      ],
    ),
  );
}
