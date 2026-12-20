import 'package:flutter/material.dart';
import '../../../core/widgets/directory_widgets.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/utils/money.dart';
import '../../shop/presentation/commerce_widgets.dart';
import '../domain/guest_house.dart';

const stayInk = Color(0xFF143E43);
const stayOnInk = Color(0xFFF0FFF9);

String stayPrice(int amount) => formatUgx(amount.toDouble());
String stayError(Object error) =>
    error is ApiException ? error.message : 'Something went wrong. Try again.';

Future<DateTime?> pickStayTime(
  BuildContext context, {
  DateTime? value,
  DateTime? earliest,
}) async {
  final now = kampalaClock(earliest ?? DateTime.now());
  final initial = value == null ? now : kampalaClock(value);
  final firstDay = DateTime(now.year, now.month, now.day);
  final lastDay = firstDay.add(const Duration(days: 730));
  final initialDay = DateTime(initial.year, initial.month, initial.day);
  final day = await showDatePicker(
    context: context,
    firstDate: firstDay,
    lastDate: lastDay,
    initialDate: initialDay.isBefore(firstDay) || initialDay.isAfter(lastDay)
        ? firstDay
        : initialDay,
  );
  if (day == null || !context.mounted) return null;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: initial.hour, minute: initial.minute),
    helpText: 'Choose time in Kampala',
  );
  if (time == null) return null;
  return DateTime.utc(
    day.year,
    day.month,
    day.day,
    time.hour,
    time.minute,
  ).subtract(const Duration(hours: 3));
}

class StayDateField extends StatelessWidget {
  const StayDateField({
    super.key,
    required this.label,
    required this.value,
    required this.onSelected,
    this.earliest,
    this.clearable = false,
  });

  final String label;
  final DateTime? value, earliest;
  final ValueChanged<DateTime?> onSelected;
  final bool clearable;

  @override
  Widget build(BuildContext context) => Card.filled(
    margin: EdgeInsets.zero,
    child: DirectoryListTile(
      leading: const Icon(Icons.calendar_today_outlined),
      title: Text(label),
      subtitle: Text(value == null ? 'Choose date and time' : stayTime(value!)),
      trailing: clearable && value != null
          ? IconButton(
              tooltip: 'Clear $label',
              onPressed: () => onSelected(null),
              icon: const Icon(Icons.close_rounded),
            )
          : const Icon(Icons.chevron_right_rounded),
      onTap: () async {
        final selected = await pickStayTime(
          context,
          value: value,
          earliest: earliest,
        );
        if (selected != null && context.mounted) onSelected(selected);
      },
    ),
  );
}

class StayPhoto extends StatelessWidget {
  const StayPhoto({super.key, this.url, this.aspectRatio = 1.8});
  final String? url;
  final double aspectRatio;

  @override
  Widget build(BuildContext context) => AspectRatio(
    aspectRatio: aspectRatio,
    child: url != null
        ? CommerceImage(url)
        : const ColoredBox(
            color: stayInk,
            child: Center(
              child: Icon(
                Icons.night_shelter_outlined,
                color: stayOnInk,
                size: 42,
              ),
            ),
          ),
  );
}

class StayRates extends StatelessWidget {
  const StayRates({super.key, this.hourly, this.daily});
  final int? hourly, daily;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme.labelLarge;
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      children: [
        if (hourly != null) Text('${stayPrice(hourly!)} / hour', style: text),
        if (daily != null) Text('${stayPrice(daily!)} / day', style: text),
      ],
    );
  }
}

class StaySectionTitle extends StatelessWidget {
  const StaySectionTitle(this.title, {super.key});
  final String title;

  @override
  Widget build(BuildContext context) => Text(
    title,
    style: Theme.of(
      context,
    ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
  );
}
