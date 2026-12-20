import 'package:flutter/material.dart';

import 'ride_booking_theme.dart';

class RideAboutScreen extends StatelessWidget {
  const RideAboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: RideBookingTheme.background,
      appBar: AppBar(
        backgroundColor: RideBookingTheme.background,
        foregroundColor: RideBookingTheme.textPrimary,
        elevation: 0,
        title: const Text('About Us', style: RideBookingTheme.headline),
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: RideBookingTheme.accent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: const Icon(
              Icons.directions_car_filled_rounded,
              color: Colors.black,
              size: 36,
            ),
          ),
          const SizedBox(height: 18),
          const Text('Gabla Ride', style: RideBookingTheme.headline),
          const SizedBox(height: 10),
          const Text(
            'Gabla Ride connects you with nearby, approved drivers for '
            'quick, upfront-priced car trips across town - part of the '
            'wider Gabla app alongside shopping, services and bus tickets.',
            style: RideBookingTheme.body,
          ),
          const SizedBox(height: 24),
          const Text(
            'How matching works',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'The moment you request a ride, we find the nearest available, '
            'approved driver and show you their details before anything is '
            'sent to them. Once you confirm, they have a short window to '
            'accept - if they can\'t, we automatically try the next nearest '
            'driver for you.',
            style: RideBookingTheme.caption,
          ),
          const SizedBox(height: 24),
          const Text(
            'Every driver is reviewed',
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: 15,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Drivers submit their permit and vehicle details and are '
            'approved by the Gabla team before they can go online and '
            'receive ride requests.',
            style: RideBookingTheme.caption,
          ),
        ],
      ),
    );
  }
}
