import 'package:flutter/material.dart';

import '../../core/network/api_exception.dart';
import '../../core/widgets/directory_widgets.dart';
import '../guest_houses/domain/guest_house.dart' show stayTime;
import '../guest_houses/presentation/stay_widgets.dart' show pickStayTime;
import '../shop/presentation/commerce_widgets.dart';
import 'venue_data.dart';

const venueAccent = Color(0xFFA94313);

final _venueTheme = ThemeData(
  colorScheme: ColorScheme.fromSeed(seedColor: venueAccent),
  scaffoldBackgroundColor: directoryCanvas,
  fontFamily: 'Inter',
  inputDecorationTheme: const InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    border: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
    ),
    enabledBorder: OutlineInputBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
      borderSide: BorderSide(color: directoryControl),
    ),
  ),
);

String venueTime(DateTime value) => stayTime(value);

String venueError(Object error) =>
    error is ApiException ? error.message : 'Something went wrong. Try again.';

void venueMessage(BuildContext context, String message) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(message)));

class VenuePage extends StatelessWidget {
  const VenuePage({
    super.key,
    required this.title,
    required this.body,
    this.actions,
    this.footer,
    this.fab,
  });

  final String title;
  final Widget body;
  final List<Widget>? actions;
  final Widget? footer, fab;

  @override
  Widget build(BuildContext context) => Theme(
    data: _venueTheme,
    child: Scaffold(
      appBar: AppBar(
        backgroundColor: directoryCanvas,
        foregroundColor: directoryInk,
        scrolledUnderElevation: 0,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        actions: actions,
      ),
      body: SafeArea(top: false, bottom: footer == null, child: body),
      floatingActionButton: fab,
      bottomNavigationBar: footer == null
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: footer,
              ),
            ),
    ),
  );
}

class VenuePhoto extends StatelessWidget {
  const VenuePhoto(this.url, {super.key});
  final String? url;

  @override
  Widget build(BuildContext context) => url == null
      ? const ColoredBox(
          color: Color(0xFFF8E7DC),
          child: Center(
            child: Icon(
              Icons.celebration_outlined,
              color: venueAccent,
              size: 34,
            ),
          ),
        )
      : CommerceImage(url);
}

class VenueTitle extends StatelessWidget {
  const VenueTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: const TextStyle(
      color: directoryInk,
      fontWeight: FontWeight.w700,
      fontSize: 21,
      letterSpacing: -.5,
    ),
  );
}

String venueHours(VenueSpace space) {
  String clock(int time) {
    final hour = time ~/ 60;
    final minute = time % 60;
    return '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';
  }

  final next = space.closesMinute <= space.opensMinute ? ' next day' : '';
  final days = space.weekdays.length == 7
      ? 'Every day'
      : [
          for (var day = 0; day < 7; day++)
            if (space.weekdays.contains((day + 1) % 7))
              const ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'][day],
        ].join(', ');
  return '$days · ${clock(space.opensMinute)}–${clock(space.closesMinute)}$next';
}

String? venueRangeError(
  DateTime? start,
  DateTime? end, {
  bool allowStarted = false,
}) {
  if (start == null || end == null) {
    return 'Choose both a start and an end time.';
  }
  final duration = end.difference(start);
  final now = DateTime.now();
  if ((!allowStarted && !start.isAfter(now)) ||
      !end.isAfter(now) ||
      duration < const Duration(minutes: 30) ||
      duration > const Duration(hours: 24)) {
    return allowStarted
        ? 'The block must end in the future and last between 30 minutes and 24 hours.'
        : 'Choose a future time between 30 minutes and 24 hours.';
  }
  return null;
}

class VenueDates extends StatelessWidget {
  const VenueDates({
    super.key,
    required this.start,
    required this.end,
    required this.onStart,
    required this.onEnd,
  });

  final DateTime? start, end;
  final ValueChanged<DateTime> onStart, onEnd;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (label, value, earliest, onChange) in [
        ('Starts', start, null, onStart),
        ('Ends', end, start, onEnd),
      ])
        DirectoryListTile(
          leading: const Icon(Icons.calendar_today_outlined),
          title: Text(label),
          subtitle: Text(
            value == null ? 'Choose date and time' : venueTime(value),
          ),
          onTap: () async {
            final date = await pickStayTime(
              context,
              value: value ?? earliest,
              earliest: earliest,
            );
            if (date != null && context.mounted) onChange(date);
          },
        ),
      const Text(
        'Times are shown in Kampala time.',
        style: TextStyle(color: directoryMuted, fontSize: 12),
      ),
    ],
  );
}

class VenuePager extends StatelessWidget {
  const VenuePager({
    super.key,
    required this.page,
    required this.more,
    required this.onPage,
  });

  final int page;
  final bool more;
  final ValueChanged<int> onPage;

  @override
  Widget build(BuildContext context) {
    if (page == 1 && !more) return const SizedBox.shrink();
    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        TextButton(
          onPressed: page > 1 ? () => onPage(page - 1) : null,
          child: const Text('Previous'),
        ),
        Text('Page $page'),
        TextButton(
          onPressed: more ? () => onPage(page + 1) : null,
          child: const Text('Next'),
        ),
      ],
    );
  }
}
