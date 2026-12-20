import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../../core/widgets/directory_widgets.dart';
import 'venue_data.dart';
import 'venue_widgets.dart';

class VenueBookingsScreen extends ConsumerStatefulWidget {
  const VenueBookingsScreen({super.key, this.host = false});
  final bool host;

  @override
  ConsumerState<VenueBookingsScreen> createState() =>
      _VenueBookingsScreenState();
}

class _VenueBookingsScreenState extends ConsumerState<VenueBookingsScreen> {
  int _page = 1;
  String? _status;
  final _working = <String>{};

  Future<void> _decide(
    VenueBooking booking,
    String action,
    String label,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$label?'),
        content: Text(
          '${booking.space} · ${venueTime(booking.window.startsAt)}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(label),
          ),
        ],
      ),
    );
    if (ok != true || !mounted || _working.contains(booking.id)) return;
    setState(() => _working.add(booking.id));
    try {
      await ref
          .read(venueRepositoryProvider)
          .decide(booking.id, action, widget.host);
      if (!mounted) return;
      ref.invalidate(venueBookingsProvider);
      ref.invalidate(venueDetailProvider);
      ref.invalidate(venueSearchProvider);
    } catch (error) {
      if (mounted) venueMessage(context, venueError(error));
    } finally {
      if (mounted) setState(() => _working.remove(booking.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = venueBookingsProvider((
      host: widget.host,
      page: _page,
      status: _status,
    ));
    final filters = <(String?, String)>[
      (null, 'All'),
      ('pending', 'Requests'),
      ('confirmed', 'Confirmed'),
      if (widget.host) ('blocked', 'Manual blocks'),
    ];
    return VenuePage(
      title: widget.host ? 'Venue bookings' : 'My venue bookings',
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (final (status, label) in filters)
                  ChoiceChip(
                    label: Text(label),
                    selected: _status == status,
                    onSelected: (_) => setState(() {
                      _status = status;
                      _page = 1;
                    }),
                  ),
              ],
            ),
          ),
          Expanded(
            child: AsyncValueView(
              value: ref.watch(provider),
              onRetry: () => ref.invalidate(provider),
              data: (context, data) => RefreshIndicator(
                onRefresh: () async {
                  await ref.refresh(provider.future).then<void>((_) {});
                },
                child: ListView(
                  key: PageStorageKey((_status, _page)),
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                  children: [
                    if (data.items.isEmpty)
                      const DirectoryPanel(
                        child: Text('No bookings here yet.'),
                      ),
                    for (final booking in data.items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: _BookingCard(
                          booking: booking,
                          host: widget.host,
                          onAction: _working.contains(booking.id)
                              ? null
                              : (action, label) =>
                                    _decide(booking, action, label),
                        ),
                      ),
                    VenuePager(
                      page: _page,
                      more: data.more,
                      onPage: (page) => setState(() => _page = page),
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

class _BookingCard extends StatelessWidget {
  const _BookingCard({
    required this.booking,
    required this.host,
    this.onAction,
  });
  final VenueBooking booking;
  final bool host;
  final void Function(String, String)? onAction;

  @override
  Widget build(BuildContext context) {
    final future = booking.window.startsAt.isAfter(DateTime.now());
    final pending = booking.status == 'pending';
    final actions = <(String, String)>[
      if (host && pending && future) ('approve', 'Confirm booking'),
      if (host && pending) ('decline', 'Decline'),
      if (future && (booking.status == 'confirmed' || (!host && pending)))
        ('cancel', 'Cancel booking'),
      if (host && booking.status == 'blocked') ('unblock', 'Remove block'),
    ];
    final label = switch (booking.status) {
      'pending' => 'Awaiting review',
      'blocked' => 'Booked outside Gabla',
      'confirmed' => 'Confirmed',
      'declined' => 'Declined',
      _ => booking.external ? 'Block removed' : 'Cancelled',
    };
    return DirectoryPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DirectoryListTile(
            leading: const Icon(Icons.event_available_outlined),
            title: Text('${booking.venue} · ${booking.space}'),
            subtitle: Text(label),
          ),
          Text(
            '${venueTime(booking.window.startsAt)} to ${venueTime(booking.window.endsAt)}',
          ),
          if (host && booking.guestName != null)
            Text('Requested by ${booking.guestName}'),
          if (booking.package case final package?)
            Text('$package · ${booking.guests} guests'),
          if (booking.extras.isNotEmpty)
            Text(booking.extras.map((extra) => extra.label).join(' · ')),
          if (booking.total case final total?)
            Text(
              formatUgx(total),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          if (booking.note.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(booking.note),
            ),
          if (actions.isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                for (final (action, label) in actions)
                  if (action == 'approve')
                    FilledButton(
                      onPressed: onAction == null
                          ? null
                          : () => onAction!(action, label),
                      child: Text(label),
                    )
                  else
                    TextButton(
                      onPressed: onAction == null
                          ? null
                          : () => onAction!(action, label),
                      child: Text(label),
                    ),
              ],
            ),
        ],
      ),
    );
  }
}
