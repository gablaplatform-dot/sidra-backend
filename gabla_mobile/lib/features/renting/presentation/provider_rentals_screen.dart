import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/money.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/directory_widgets.dart';
import '../../education/education_browse.dart';
import '../../education/education_data.dart';
import '../../guest_houses/domain/guest_house.dart';
import '../../professionals/professional_data.dart';
import '../../venues/venue_data.dart';
import '../../shop/domain/product.dart';
import '../../shop/presentation/commerce_widgets.dart';
import '../application/provider_rentals.dart';

class ProviderServicesScreen extends StatelessWidget {
  const ProviderServicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const destinations = [
      (
        'Rentals',
        'Manage the homes you list for rent',
        'renting',
        '/profile/services/rentals',
      ),
      (
        'Guest Houses',
        'Manage sites, rooms and booking requests',
        'guest_houses',
        stayHostRoot,
      ),
      (
        'Professionals',
        'Manage professional profiles and services',
        'professionals',
        professionalManageRoot,
      ),
      ('Education', 'Manage institutions and courses', '', educationManageRoot),
      (
        'Venues',
        'Manage spaces, packages and bookings',
        'venues',
        venueHostRoot,
      ),
    ];
    return Scaffold(
      backgroundColor: directoryCanvas,
      appBar: AppBar(
        backgroundColor: directoryCanvas,
        foregroundColor: directoryInk,
        title: const Text(
          'My services',
          style: TextStyle(fontFamily: 'Inter', fontWeight: FontWeight.w700),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DirectoryPanel(
            child: Column(
              children: [
                for (final (title, subtitle, artwork, route) in destinations)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: DirectoryRow(
                      title: title,
                      subtitle: subtitle,
                      leading: route == educationManageRoot
                          ? const EducationIcon()
                          : Image.asset(
                              'assets/artwork/services_$artwork.webp',
                              excludeFromSemantics: true,
                            ),
                      onTap: () => context.push(route),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class ProviderRentalsScreen extends ConsumerWidget {
  const ProviderRentalsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rentals = ref.watch(providerRentalsProvider);
    final category = ref.watch(providerRentalCategoryProvider);
    final colors = Theme.of(context).colorScheme;
    void add() => context.push('/profile/services/rentals/new');

    return Scaffold(
      appBar: const CommerceAppBar(title: 'My rentals'),
      floatingActionButton: category.valueOrNull == null
          ? null
          : FloatingActionButton.extended(
              onPressed: add,
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add rental'),
            ),
      body: AsyncValueView(
        value: rentals,
        onRetry: () {
          ref.invalidate(providerRentalCategoryProvider);
          ref.invalidate(providerRentalsProvider);
        },
        data: (context, rows) {
          if (category.valueOrNull == null) {
            return const Center(
              child: CommerceEmpty(
                title: 'Rentals are unavailable',
                message: 'The Renting category could not be found.',
              ),
            );
          }
          if (rows.isEmpty) {
            return const Center(
              child: CommerceEmpty(
                title: 'No rentals yet',
                message: 'Add a property to start showing it to renters.',
                icon: Icons.house_outlined,
              ),
            );
          }
          return RefreshIndicator(
            onRefresh: () => ref.refresh(providerRentalsProvider.future),
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 96),
              itemCount: rows.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (context, index) {
                final row = rows[index];
                final property = Product.fromJson(row);
                final address =
                    property.customFields['neighbourhood']?.toString() ??
                    property.address;
                final status = switch (row['status']) {
                  'approved' => 'Published',
                  'pending' => 'Pending review',
                  'suspended' => 'Suspended',
                  _ => null,
                };
                return DirectoryListTile(
                  title: Text(property.name),
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox.square(
                      dimension: 50,
                      child: CommerceImage(property.imageUrl),
                    ),
                  ),
                  subtitle: Text(
                    [
                      if (address != null && address.isNotEmpty) address,
                      if (property.price > 0)
                        '${formatUgx(property.price)} / month'
                      else
                        'Contact for rent',
                      if (status != null) status,
                    ].join(' · '),
                  ),
                  onTap: () => context.push(
                    '/profile/services/rentals/${Uri.encodeComponent(property.id)}/edit',
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
