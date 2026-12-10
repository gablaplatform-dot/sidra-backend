import 'package:flutter/material.dart';

import 'ride_booking_theme.dart';

/// Shows the payment methods ride trips actually support - cash and mobile
/// money, charged per trip (see `RideService#completeTrip`). There's no
/// saved-card/wallet-on-file backend yet, so this is informational rather
/// than a "manage your cards" screen.
class PaymentMethodsScreen extends StatelessWidget {
  const PaymentMethodsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RideBookingTheme.background,
      appBar: AppBar(
        backgroundColor: RideBookingTheme.background,
        foregroundColor: RideBookingTheme.textPrimary,
        elevation: 0,
        title: const Text('Payment Methods', style: RideBookingTheme.headline),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          _PaymentMethodTile(
            icon: Icons.payments_outlined,
            title: 'Cash',
            subtitle: 'Pay your driver in person at the end of the trip.',
          ),
          SizedBox(height: 12),
          _PaymentMethodTile(
            icon: Icons.phone_android_rounded,
            title: 'Mobile Money',
            subtitle:
                'Enter your number when booking - the fare is charged automatically once the trip ends.',
          ),
          SizedBox(height: 20),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'You choose how to pay each time you book a ride.',
              style: RideBookingTheme.caption,
            ),
          ),
        ],
      ),
    );
  }
}

class _PaymentMethodTile extends StatelessWidget {
  const _PaymentMethodTile({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: RideBookingTheme.surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: const BoxDecoration(
              color: RideBookingTheme.surfaceRaised,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: RideBookingTheme.accent, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: RideBookingTheme.body.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(subtitle, style: RideBookingTheme.caption),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
