import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../../core/widgets/directory_widgets.dart';
import '../../core/widgets/recovery_notice.dart';
import '../auth/application/session_controller.dart';
import '../coins/coin_contact_screen.dart';
import '../services/presentation/service_action_bar.dart';
import 'venue_data.dart';
import 'venue_widgets.dart';

enum _VenueTab { packages, gallery, info }

class VenueDetailScreen extends ConsumerStatefulWidget {
  const VenueDetailScreen({super.key, required this.id, this.initialWindow});
  final String id;
  final VenueWindow? initialWindow;

  @override
  ConsumerState<VenueDetailScreen> createState() => _VenueDetailScreenState();
}

class _VenueDetailScreenState extends ConsumerState<VenueDetailScreen> {
  _VenueTab _tab = _VenueTab.packages;
  late VenueWindow? _window = widget.initialWindow;

  Future<void> _chooseTime() async {
    final result = await Navigator.push<VenueWindow>(
      context,
      MaterialPageRoute(builder: (_) => _AvailabilityPicker(initial: _window)),
    );
    if (result != null && mounted) setState(() => _window = result);
  }

  Future<void> _request(
    Venue venue,
    VenueSpace space,
    VenuePackage plan,
  ) async {
    final session = await ref
        .read(sessionControllerProvider.future)
        .onError((_, _) => null);
    if (!mounted) return;
    if (session == null) {
      final next = Uri(
        path: '$venueRoot/site/${venue.id}',
        queryParameters: venueWindowQuery(_window),
      );
      context.push(
        Uri(
          path: '/login',
          queryParameters: {'next': next.toString()},
        ).toString(),
      );
      return;
    }
    final sent = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _RequestVenue(
          venue: venue,
          space: space,
          plan: plan,
          initial: _window,
        ),
      ),
    );
    if (!mounted) return;
    ref.invalidate(venueDetailProvider((id: widget.id, window: _window)));
    if (sent == true) {
      ref.invalidate(venueBookingsProvider);
      venueMessage(
        context,
        'Request sent. It’s not confirmed until the venue approves.',
      );
      context.push('$venueRoot/bookings');
    }
  }

  @override
  Widget build(BuildContext context) {
    final source = venueDetailProvider((id: widget.id, window: _window));
    final details = ref.watch(source);
    return VenuePage(
      title: 'Venue details',
      footer: details.valueOrNull?.hasContact == true
          ? FilledButton.icon(
              onPressed: () =>
                  context.push('$venueRoot/site/${widget.id}/contact'),
              icon: const Icon(Icons.call_outlined),
              label: const Text('Contact venue'),
            )
          : null,
      body: AsyncValueView(
        value: details,
        onRetry: () => ref.invalidate(source),
        data: (context, venue) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
          children: [
            Material(
              color: Colors.white,
              shape: directoryRowShape,
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AspectRatio(
                    aspectRatio: 1.9,
                    child: VenuePhoto(venue.photos.firstOrNull),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        VenueTitle(venue.name),
                        const SizedBox(height: 4),
                        Text(
                          venue.address,
                          style: const TextStyle(color: directoryMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Semantics(
              label: 'Venue sections',
              child: SegmentedButton<_VenueTab>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: _VenueTab.packages,
                    label: Text('Packages'),
                  ),
                  ButtonSegment(
                    value: _VenueTab.gallery,
                    label: Text('Gallery'),
                  ),
                  ButtonSegment(value: _VenueTab.info, label: Text('Info')),
                ],
                selected: {_tab},
                onSelectionChanged: (value) =>
                    setState(() => _tab = value.single),
              ),
            ),
            const SizedBox(height: 14),
            if (_tab == _VenueTab.packages) ...[
              DirectoryListTile(
                leading: const Icon(Icons.calendar_month_outlined),
                title: Text(
                  _window == null ? 'Check availability' : 'Event time',
                ),
                subtitle: _window == null
                    ? null
                    : Text(
                        '${venueTime(_window!.startsAt)} to ${venueTime(_window!.endsAt)}',
                      ),
                trailing: _window == null
                    ? null
                    : IconButton(
                        tooltip: 'Clear selected time',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(() => _window = null),
                      ),
                onTap: _chooseTime,
              ),
              if (venue.spaces.isEmpty)
                const DirectoryPanel(
                  child: Text('No packages are published for this venue.'),
                ),
              for (final space in venue.spaces)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: DirectoryPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          space.name,
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 12,
                          runSpacing: 4,
                          children: [
                            Text(
                              'Up to ${space.capacity} guests',
                              style: const TextStyle(color: directoryMuted),
                            ),
                            if (space.available case final available?)
                              Text(
                                available ? 'Available' : 'Unavailable',
                                style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  color: available
                                      ? const Color(0xFF176247)
                                      : const Color(0xFF9B332D),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        for (final plan in space.packages)
                          DirectoryListTile(
                            title: Text(plan.name),
                            subtitle: Text('From ${formatUgx(plan.baseUgx)}'),
                            onTap: space.available == false
                                ? null
                                : () => _request(venue, space, plan),
                          ),
                      ],
                    ),
                  ),
                ),
            ],
            if (_tab == _VenueTab.gallery)
              _Gallery(
                urls: {
                  ...venue.photos,
                  for (final space in venue.spaces) ...space.photos,
                }.toList(),
              ),
            if (_tab == _VenueTab.info) ...[
              DirectoryPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const VenueTitle('About the venue'),
                    if (venue.host case final host? when host.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Hosted by $host',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                    const SizedBox(height: 10),
                    Text(venue.info),
                  ],
                ),
              ),
              for (final space in venue.spaces)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: DirectoryPanel(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        VenueTitle(space.name),
                        const SizedBox(height: 4),
                        Text(
                          venueHours(space),
                          style: const TextStyle(color: directoryMuted),
                        ),
                        if (space.info.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(space.info),
                        ],
                        if (space.amenities.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(space.amenities.join(' · ')),
                        ],
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Gallery extends StatelessWidget {
  const _Gallery({required this.urls});
  final List<String> urls;

  @override
  Widget build(BuildContext context) {
    if (urls.isEmpty) {
      return const DirectoryPanel(child: Text('No venue photos yet.'));
    }
    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: urls.length,
      itemBuilder: (context, index) => Material(
        shape: directoryRowShape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showDialog<void>(
            context: context,
            builder: (context) => Dialog(
              clipBehavior: Clip.antiAlias,
              child: AspectRatio(
                aspectRatio: 1,
                child: InteractiveViewer(child: VenuePhoto(urls[index])),
              ),
            ),
          ),
          child: VenuePhoto(urls[index]),
        ),
      ),
    );
  }
}

class _AvailabilityPicker extends StatefulWidget {
  const _AvailabilityPicker({this.initial});
  final VenueWindow? initial;

  @override
  State<_AvailabilityPicker> createState() => _AvailabilityPickerState();
}

class _AvailabilityPickerState extends State<_AvailabilityPicker> {
  late DateTime? _start = widget.initial?.startsAt;
  late DateTime? _end = widget.initial?.endsAt;

  @override
  Widget build(BuildContext context) => VenuePage(
    title: 'Check availability',
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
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
      ],
    ),
    footer: FilledButton(
      onPressed: () {
        final error = venueRangeError(_start, _end);
        if (error != null) return venueMessage(context, error);
        Navigator.pop(context, (startsAt: _start!, endsAt: _end!));
      },
      child: const Text('Check spaces'),
    ),
  );
}

class _RequestVenue extends ConsumerStatefulWidget {
  const _RequestVenue({
    required this.venue,
    required this.space,
    required this.plan,
    this.initial,
  });
  final Venue venue;
  final VenueSpace space;
  final VenuePackage plan;
  final VenueWindow? initial;

  @override
  ConsumerState<_RequestVenue> createState() => _RequestVenueState();
}

class _RequestVenueState extends ConsumerState<_RequestVenue> {
  late DateTime? _start = widget.initial?.startsAt;
  late DateTime? _end = widget.initial?.endsAt;
  late final _selected = widget.plan.extras.map((extra) => extra.id).toSet();
  final _guests = TextEditingController();
  final _notes = TextEditingController();
  bool _sending = false;
  bool _requestUnconfirmed = false;
  String? _lastBody;
  String? _requestId;

  @override
  void dispose() {
    _guests.dispose();
    _notes.dispose();
    super.dispose();
  }

  int _total(int guests) =>
      widget.plan.baseUgx +
      widget.plan.extras
          .where((extra) => _selected.contains(extra.id))
          .fold(0, (total, extra) => total + extra.cost(guests));

  Future<void> _send() async {
    if (_sending) return;
    final error = venueRangeError(_start, _end);
    if (error != null) return venueMessage(context, error);
    final guests = int.tryParse(_guests.text.trim());
    if (guests == null || guests < 1 || guests > widget.space.capacity) {
      return venueMessage(
        context,
        'Enter a guest count from 1 to ${widget.space.capacity}.',
      );
    }
    final total = _total(guests);
    if (total > 2147483647) {
      return venueMessage(
        context,
        'The total is too high. Remove an extra or choose another package.',
      );
    }
    final request = <String, dynamic>{
      ...venueWindowQuery((startsAt: _start!, endsAt: _end!)),
      'guests': guests,
      'packageId': widget.plan.id,
      'packageVersion': widget.plan.version,
      'extraIds': _selected.toList()..sort(),
      'expectedTotalUgx': total,
      'note': _notes.text.trim(),
    };
    FocusScope.of(context).unfocus();
    final encoded = jsonEncode(request);
    if (_lastBody != encoded) {
      _lastBody = encoded;
      _requestId = const Uuid().v4();
    }
    setState(() {
      _sending = true;
      _requestUnconfirmed = false;
    });
    try {
      await ref.read(venueRepositoryProvider).request(widget.space.id, {
        ...request,
        'requestId': _requestId,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) setState(() => _requestUnconfirmed = true);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final guests = int.tryParse(_guests.text.trim()) ?? 0;
    return VenuePage(
      title: 'Request a venue',
      body: AbsorbPointer(
        absorbing: _sending,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            VenueTitle(widget.plan.name),
            const SizedBox(height: 5),
            Text('${widget.venue.name} · ${widget.space.name}'),
            if (widget.plan.info.isNotEmpty) ...[
              const SizedBox(height: 5),
              Text(widget.plan.info),
            ],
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
              controller: _guests,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Number of guests',
                helperText: 'Up to ${widget.space.capacity} guests',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 14),
            DirectoryPanel(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const VenueTitle('Package breakdown'),
                  const SizedBox(height: 8),
                  DirectoryListTile(
                    title: const Text('Venue hire'),
                    subtitle: Text(formatUgx(widget.plan.baseUgx)),
                  ),
                  for (final extra in widget.plan.extras)
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(extra.label),
                      subtitle: Text(
                        '${formatUgx(extra.price)}${extra.perGuest ? ' per guest' : ''}',
                      ),
                      value: _selected.contains(extra.id),
                      onChanged: (checked) => setState(() {
                        if (checked == true) {
                          _selected.add(extra.id);
                        } else {
                          _selected.remove(extra.id);
                        }
                      }),
                    ),
                  Text(
                    'Estimated total: ${formatUgx(_total(guests.clamp(0, widget.space.capacity)))}',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _notes,
              maxLength: 600,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Event notes (optional)',
              ),
            ),
            const Text(
              'Your booking is not confirmed until the venue approves.',
            ),
          ],
        ),
      ),
      footer: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_requestUnconfirmed)
            const RecoveryNotice(
              title: 'Request not confirmed',
              message: bookingRequestNotConfirmed,
            ),
          FilledButton(
            onPressed: _sending ? null : _send,
            child: Text(
              _sending ? bookingRequestPendingLabel : bookingRequestLabel,
            ),
          ),
        ],
      ),
    );
  }
}

class VenueContactScreen extends ConsumerWidget {
  const VenueContactScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return CoinContactScreen(
      title: 'Contact venue',
      heading: 'Venue phone number',
      quote: venueContactProvider(id),
      reveal: (ref, cost) =>
          ref.read(venueRepositoryProvider).revealContact(id, cost),
    );
  }
}
