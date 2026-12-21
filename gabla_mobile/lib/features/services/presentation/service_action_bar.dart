import 'package:flutter/material.dart';

/// Full-width service action with room for translated and enlarged text.
class ServiceActionBar extends StatelessWidget {
  const ServiceActionBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    color: Theme.of(context).scaffoldBackgroundColor,
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: SizedBox(
          width: double.infinity,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: child,
          ),
        ),
      ),
    ),
  );
}

const bookingRequestLabel = 'Send booking request';
const bookingRequestPendingLabel = 'Sending request…';
const bookingRequestNotConfirmed =
    'We couldn’t confirm your request. Your details are still here. '
    'Check your bookings before sending again.';
