import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../auth/application/auth_controller.dart';
import '../../auth/application/session_controller.dart';
import 'ride_booking_theme.dart';

/// The rider's ride-specific profile menu - a dedicated, dark-themed screen
/// matching the reference "booking app" design, distinct from the main
/// app's shared `ProfileScreen` ("Your space", used by shop/bus/bookings).
class RideProfileScreen extends ConsumerWidget {
  const RideProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(sessionControllerProvider).valueOrNull?.user;
    final entries = <(IconData, String, VoidCallback)>[
      (
        Icons.person_outline_rounded,
        'Edit Profile',
        () => context.push('/welcome'),
      ),
      (
        Icons.bookmark_border_rounded,
        'Saved Locations',
        () => context.push('/ride/profile/saved-locations'),
      ),
      (
        Icons.history_rounded,
        'Ride History',
        () => context.push('/ride/profile/history'),
      ),
      (
        Icons.account_balance_wallet_outlined,
        'Payment Methods',
        () => context.push('/ride/profile/payment-methods'),
      ),
      (
        Icons.info_outline_rounded,
        'About Us',
        () => context.push('/ride/profile/about'),
      ),
      (
        Icons.settings_outlined,
        'Settings',
        () => context.push('/settings/appearance'),
      ),
    ];

    return Scaffold(
      backgroundColor: RideBookingTheme.background,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 4, 16, 8),
              child: Row(
                children: [
                  IconButton(
                    onPressed: () =>
                        context.canPop() ? context.pop() : context.go('/ride'),
                    icon: const Icon(
                      Icons.arrow_back_ios_new_rounded,
                      color: RideBookingTheme.textPrimary,
                      size: 18,
                    ),
                  ),
                  const Text('Profile', style: RideBookingTheme.headline),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Center(
              child: Column(
                children: [
                  CircleAvatar(
                    radius: 42,
                    backgroundColor: RideBookingTheme.accent,
                    foregroundImage: (user?.avatarUrl?.isNotEmpty ?? false)
                        ? NetworkImage(user!.avatarUrl!)
                        : null,
                    child: (user?.avatarUrl?.isNotEmpty ?? false)
                        ? null
                        : Text(
                            user?.name.isNotEmpty == true
                                ? user!.name.characters.first.toUpperCase()
                                : 'G',
                            style: const TextStyle(
                              color: Colors.black,
                              fontWeight: FontWeight.w900,
                              fontSize: 28,
                            ),
                          ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    user?.name ?? 'Your account',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 18,
                    ),
                  ),
                  if (user?.email.isNotEmpty == true)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        user!.email,
                        style: RideBookingTheme.caption,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                itemCount: entries.length + 1,
                separatorBuilder: (_, _) =>
                    const Divider(color: RideBookingTheme.divider, height: 1),
                itemBuilder: (context, index) {
                  if (index == entries.length) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: _RideProfileRow(
                        icon: Icons.logout_rounded,
                        label: 'Logout',
                        color: RideBookingTheme.danger,
                        onTap: () async {
                          await ref.read(authControllerProvider.notifier).signOut();
                          if (context.mounted) context.go('/home');
                        },
                      ),
                    );
                  }
                  final (icon, label, onTap) = entries[index];
                  return _RideProfileRow(icon: icon, label: label, onTap: onTap);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RideProfileRow extends StatelessWidget {
  const _RideProfileRow({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color = RideBookingTheme.textPrimary,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: Row(
          children: [
            Icon(icon, color: color, size: 20),
            const SizedBox(width: 16),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (color == RideBookingTheme.textPrimary)
              const Icon(
                Icons.chevron_right_rounded,
                color: RideBookingTheme.textMuted,
              ),
          ],
        ),
      ),
    );
  }
}
