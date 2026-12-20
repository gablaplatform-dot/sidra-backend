import 'package:flutter/material.dart';

import '../../../core/widgets/directory_widgets.dart';

/// Shows the payment methods ride trips actually support - cash and mobile
/// money, charged per trip (see `RideService#completeTrip`). There's no
/// saved-card/wallet-on-file backend yet, so this is informational rather
/// than a "manage your cards" screen.
class PaymentMethodsScreen extends StatelessWidget {
  const PaymentMethodsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: directoryCanvas,
      appBar: AppBar(
        backgroundColor: directoryCanvas,
        foregroundColor: directoryInk,
        elevation: 0,
        title: const Text('Payment Methods'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: const [
          DirectoryListTile(
            leading: Icon(Icons.payments_outlined),
            title: Text('Cash'),
            subtitle: Text('Pay your driver in person at the end of the trip.'),
          ),
          SizedBox(height: 12),
          DirectoryListTile(
            leading: Icon(Icons.phone_android_rounded),
            title: Text('Mobile Money'),
            subtitle: Text(
              'Enter your number when booking - the fare is charged automatically once the trip ends.',
            ),
          ),
          SizedBox(height: 20),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              'You choose how to pay each time you book a ride.',
              style: TextStyle(color: directoryMuted),
            ),
          ),
        ],
      ),
    );
  }
}
