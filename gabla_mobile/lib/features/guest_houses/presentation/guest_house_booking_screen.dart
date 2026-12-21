import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/recovery_notice.dart';
import '../../services/presentation/service_action_bar.dart';
import '../../shop/presentation/listing_detail_shimmer.dart';
import '../application/guest_house_providers.dart';
import '../domain/guest_house.dart';
import 'stay_widgets.dart';

class GuestHouseBookingScreen extends ConsumerStatefulWidget {
  const GuestHouseBookingScreen({super.key, required this.siteId});
  final String siteId;

  @override
  ConsumerState<GuestHouseBookingScreen> createState() =>
      _GuestHouseBookingScreenState();
}

class _GuestHouseBookingScreenState
    extends ConsumerState<GuestHouseBookingScreen> {
  final _rooms = <String>{};
  final _note = TextEditingController();
  final _guests = TextEditingController(text: '1');
  DateTime? _start, _end;
  StayUnit _unit = StayUnit.day;
  bool _busy = false;
  String? _acceptedRules;
  String? _requestId;
  bool _requestUnconfirmed = false;

  @override
  void dispose() {
    _guests.dispose();
    _note.dispose();
    super.dispose();
  }

  void _change(VoidCallback update) => setState(() {
    update();
    _requestId = null;
    _requestUnconfirmed = false;
  });

  Future<void> _send(
    StayRange range,
    int guests,
    int total,
    String rules,
  ) async {
    if (_busy) return;
    FocusScope.of(context).unfocus();
    _requestId ??= const Uuid().v4();
    setState(() {
      _busy = true;
      _requestUnconfirmed = false;
    });
    try {
      await ref.read(guestHouseRepositoryProvider).book(widget.siteId, {
        'roomIds': _rooms.toList(),
        'startsAt': range.start.toUtc().toIso8601String(),
        'endsAt': range.end.toUtc().toIso8601String(),
        'guests': guests,
        'unit': _unit.name,
        'note': _note.text.trim(),
        'requestId': _requestId,
        'expectedTotalUgx': total,
        'expectedRules': rules,
      });
      if (!mounted) return;
      ref.invalidate(guestHouseBookingsProvider((host: false, page: 1)));
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Request sent. It’s not confirmed until the host approves.',
          ),
        ),
      );
      context.go('$stayRoot/bookings');
    } catch (_) {
      if (mounted) setState(() => _requestUnconfirmed = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = guestHouseDetailsProvider(widget.siteId);
    final state = ref.watch(provider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Request a stay'),
        actions: [
          IconButton(
            tooltip: 'Refresh room availability',
            onPressed: _busy ? null : () => ref.invalidate(provider),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: AsyncValueView(
        value: state,
        loading: const ListingDetailShimmer(),
        onRetry: () => ref.invalidate(provider),
        data: (context, details) {
          if (!details.unlocked) {
            return Center(
              child: TextButton(
                onPressed: () => context.go('$stayRoot/site/${widget.siteId}'),
                child: const Text('Open the guest house preview first'),
              ),
            );
          }
          return _form(context, details.site);
        },
      ),
    );
  }

  Widget _form(BuildContext context, StaySite site) {
    final range = _start != null && _end != null
        ? StayRange(_start!, _end!)
        : null;
    final canRequest = range?.canRequest == true;
    final guests = int.tryParse(_guests.text.trim()) ?? 0;
    final available = {
      if (canRequest)
        for (final room in site.rooms)
          if (room.canBook(range!, _unit)) room.id,
    };
    final selected = site.rooms
        .where((room) => _rooms.contains(room.id))
        .toList();
    final capacity = selected.fold<int>(0, (sum, room) => sum + room.capacity);
    final units = canRequest ? range!.units(_unit) : 0;
    final total =
        units *
        selected.fold<int>(0, (sum, room) => sum + (room.rate(_unit) ?? 0));
    final valid =
        canRequest &&
        selected.isNotEmpty &&
        available.containsAll(_rooms) &&
        guests > 0 &&
        guests <= capacity &&
        guests <= 240 &&
        total > 0 &&
        total <= 2147483647 &&
        (site.rules.isEmpty || _acceptedRules == site.rules);
    final colors = Theme.of(context).colorScheme;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              StaySectionTitle(site.name),
              const SizedBox(height: 6),
              Text(site.address),
              const SizedBox(height: 16),
              SegmentedButton<StayUnit>(
                segments: [
                  for (final unit in StayUnit.values)
                    ButtonSegment(value: unit, label: Text(unit.label)),
                ],
                selected: {_unit},
                onSelectionChanged: _busy
                    ? null
                    : (values) => _change(() {
                        _unit = values.single;
                        _rooms.clear();
                      }),
              ),
              const SizedBox(height: 8),
              Text(
                _unit == StayUnit.hour
                    ? 'Rates apply per started hour.'
                    : 'Rates apply per started 24-hour period.',
              ),
              const SizedBox(height: 12),
              StayDateField(
                label: 'Check-in',
                value: _start,
                onSelected: (date) {
                  if (!_busy) _change(() => _start = date);
                },
              ),
              const SizedBox(height: 8),
              StayDateField(
                label: 'Check-out',
                value: _end,
                earliest: _start,
                onSelected: (date) {
                  if (!_busy) _change(() => _end = date);
                },
              ),
              if (range != null && !canRequest) ...[
                const SizedBox(height: 8),
                Text(
                  'Choose a future stay of one hour to 90 days.',
                  style: TextStyle(color: colors.error),
                ),
              ],
              const SizedBox(height: 14),
              TextField(
                controller: _guests,
                keyboardType: TextInputType.number,
                readOnly: _busy,
                decoration: const InputDecoration(
                  labelText: 'Number of guests',
                ),
                onChanged: (_) => _change(() {}),
              ),
              const SizedBox(height: 20),
              const StaySectionTitle('Choose rooms'),
              const SizedBox(height: 8),
              if (!canRequest)
                const Text(
                  'Pick your dates and times to see which rooms are available.',
                ),
              for (final room in site.rooms)
                Card.filled(
                  margin: const EdgeInsets.only(top: 6),
                  child: CheckboxListTile(
                    secondary: const Icon(Icons.bed_outlined),
                    value: _rooms.contains(room.id),
                    title: Text(room.name),
                    subtitle: Text(
                      [
                        'Up to ${room.capacity} guests',
                        if (room.rate(_unit) case final rate?)
                          '${stayPrice(rate)} / ${_unit.name}'
                        else
                          'No ${_unit.label.toLowerCase()} rate',
                        if (canRequest && !available.contains(room.id))
                          'Unavailable for this stay',
                      ].join(' · '),
                    ),
                    onChanged:
                        _busy ||
                            (!available.contains(room.id) &&
                                !_rooms.contains(room.id))
                        ? null
                        : (checked) => _change(() {
                            if (checked == true && _rooms.length < 12) {
                              _rooms.add(room.id);
                            }
                            if (checked == false) _rooms.remove(room.id);
                          }),
                  ),
                ),
              if (selected.isNotEmpty && guests > capacity)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    'Choose enough rooms for everyone.',
                    style: TextStyle(color: colors.error),
                  ),
                ),
              const SizedBox(height: 14),
              if (site.rules.isNotEmpty)
                Card.filled(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: CheckboxListTile(
                    value: _acceptedRules == site.rules,
                    onChanged: _busy
                        ? null
                        : (value) => _change(
                            () => _acceptedRules = value == true
                                ? site.rules
                                : null,
                          ),
                    title: const Text('I agree to the house rules'),
                    subtitle: Text(site.rules),
                  ),
                ),
              TextField(
                controller: _note,
                readOnly: _busy,
                maxLength: 600,
                maxLines: 2,
                onChanged: (_) => _change(() {}),
                decoration: const InputDecoration(
                  labelText: 'Message to host (optional)',
                  hintText: 'Arrival plans or any requests',
                ),
              ),
              if (total > 0) ...[
                Text(
                  'Estimated total: ${stayPrice(total)}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                Text(
                  '${selected.length} rooms · $units ${_unit.name}${units == 1 ? '' : 's'}',
                ),
              ],
              const SizedBox(height: 8),
              const Text(
                'Your stay is not confirmed until the host approves. '
                'Arrange payment directly with the host.',
              ),
            ],
          ),
        ),
        if (_requestUnconfirmed)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: RecoveryNotice(
              title: 'Request not confirmed',
              message: bookingRequestNotConfirmed,
            ),
          ),
        ServiceActionBar(
          child: FilledButton(
            onPressed: valid && !_busy
                ? () => _send(range!, guests, total, site.rules)
                : null,
            child: Text(
              _busy ? bookingRequestPendingLabel : bookingRequestLabel,
            ),
          ),
        ),
      ],
    );
  }
}

class GuestHouseBookingsScreen extends ConsumerStatefulWidget {
  const GuestHouseBookingsScreen({super.key, this.host = false});
  final bool host;

  @override
  ConsumerState<GuestHouseBookingsScreen> createState() =>
      _GuestHouseBookingsScreenState();
}

class _GuestHouseBookingsScreenState
    extends ConsumerState<GuestHouseBookingsScreen> {
  final _busy = <String>{};
  var _page = 1;

  Future<void> _respond(StayBooking booking, String action) async {
    if (_busy.contains(booking.id)) return;
    final label = switch (action) {
      'approve' => 'Approve',
      'reject' => 'Decline',
      _ => 'Cancel',
    };
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$label this stay?'),
        content: Text(
          '${booking.siteName}\n${stayTime(booking.range.start)} – ${stayTime(booking.range.end)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Keep as is'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(label),
          ),
        ],
      ),
    );
    if (!mounted || approved != true || _busy.contains(booking.id)) return;
    setState(() => _busy.add(booking.id));
    try {
      await ref
          .read(guestHouseRepositoryProvider)
          .respond(booking.id, widget.host, action);
      if (mounted) {
        ref.invalidate(guestHouseBookingsProvider);
        ref.invalidate(guestHouseDetailsProvider);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(stayError(error))));
      }
    } finally {
      if (mounted) setState(() => _busy.remove(booking.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = guestHouseBookingsProvider((
      host: widget.host,
      page: _page,
    ));
    final bookings = ref.watch(provider);
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.host ? 'Guest house requests' : 'My stays'),
      ),
      body: AsyncValueView(
        value: bookings,
        onRetry: () => ref.invalidate(provider),
        data: (context, data) => RefreshIndicator(
          onRefresh: () async => ref.refresh(provider.future),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (data.items.isEmpty)
                Text(
                  widget.host
                      ? 'Booking requests will appear here.'
                      : 'Your guest house bookings will appear here.',
                ),
              for (final booking in data.items)
                Card.filled(
                  margin: const EdgeInsets.only(bottom: 12),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        StaySectionTitle(booking.siteName),
                        const SizedBox(height: 5),
                        Chip(
                          label: Text(booking.statusLabel),
                          backgroundColor: colors.secondaryContainer,
                          labelStyle: TextStyle(
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                        if (widget.host && booking.guestName != null)
                          Text(booking.guestName!),
                        Text(
                          '${booking.rooms.join(', ')} · ${booking.guests} guests',
                        ),
                        const SizedBox(height: 8),
                        Text('Check-in ${stayTime(booking.range.start)}'),
                        Text('Check-out ${stayTime(booking.range.end)}'),
                        const SizedBox(height: 8),
                        Text(
                          stayPrice(booking.total),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        if (booking.note.isNotEmpty) Text(booking.note),
                        if (booking.rules.isNotEmpty)
                          ExpansionTile(
                            tilePadding: EdgeInsets.zero,
                            title: const Text('House rules at booking'),
                            children: [Text(booking.rules)],
                          ),
                        if (!widget.host &&
                            booking.status == 'confirmed' &&
                            booking.hostId != null)
                          TextButton.icon(
                            onPressed: () =>
                                context.push('/provider/${booking.hostId}'),
                            icon: const Icon(
                              Icons.storefront_outlined,
                              size: 18,
                            ),
                            label: const Text('Contact host'),
                          ),
                        if (booking.range.start.isAfter(DateTime.now()))
                          Wrap(
                            spacing: 8,
                            children: [
                              if (widget.host &&
                                  booking.status == 'pending') ...[
                                FilledButton(
                                  onPressed: _busy.contains(booking.id)
                                      ? null
                                      : () => _respond(booking, 'approve'),
                                  child: const Text('Approve'),
                                ),
                                TextButton(
                                  onPressed: _busy.contains(booking.id)
                                      ? null
                                      : () => _respond(booking, 'reject'),
                                  child: const Text('Decline'),
                                ),
                              ],
                              if (booking.status == 'confirmed' ||
                                  (!widget.host && booking.status == 'pending'))
                                TextButton(
                                  onPressed: _busy.contains(booking.id)
                                      ? null
                                      : () => _respond(booking, 'cancel'),
                                  child: const Text('Cancel stay'),
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              if (data.total > 30)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    TextButton(
                      onPressed: _page > 1
                          ? () => setState(() => _page--)
                          : null,
                      child: const Text('Previous'),
                    ),
                    Text('Page $_page'),
                    TextButton(
                      onPressed: _page * 30 < data.total
                          ? () => setState(() => _page++)
                          : null,
                      child: const Text('Next'),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
