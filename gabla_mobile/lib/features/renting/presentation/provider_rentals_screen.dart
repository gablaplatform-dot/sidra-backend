import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/utils/money.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../guest_houses/domain/guest_house.dart';
import '../../professionals/professional_data.dart';
import '../../shop/domain/product.dart';
import '../../shop/presentation/commerce_widgets.dart';
import '../application/provider_rentals.dart';

class ProviderServicesScreen extends StatelessWidget {
  const ProviderServicesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: const CommerceAppBar(title: 'My services'),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Card(
            margin: EdgeInsets.zero,
            color: colors.primaryContainer,
            elevation: 0,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              leading: CircleAvatar(
                backgroundColor: colors.primary,
                foregroundColor: colors.onPrimary,
                child: const Icon(Icons.home_work_rounded),
              ),
              title: const Text(
                'Rentals',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Manage the homes you list for rent'),
              textColor: colors.onPrimaryContainer,
              iconColor: colors.onPrimaryContainer,
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push('/profile/services/rentals'),
            ),
          ),
          const SizedBox(height: 12),
          Card.filled(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              leading: const Icon(Icons.night_shelter_outlined),
              title: const Text(
                'Guest Houses',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Manage sites, rooms and booking requests'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(stayHostRoot),
            ),
          ),
          const SizedBox(height: 12),
          Card.filled(
            margin: EdgeInsets.zero,
            clipBehavior: Clip.antiAlias,
            child: ListTile(
              contentPadding: const EdgeInsets.all(16),
              leading: const Icon(Icons.badge_outlined),
              title: const Text(
                'Professionals',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Manage professional profiles and services'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => context.push(professionalManageRoot),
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
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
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
                return Material(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(18),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.push(
                      '/profile/services/rentals/${Uri.encodeComponent(property.id)}/edit',
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Row(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: SizedBox.square(
                              dimension: 72,
                              child: CommerceImage(property.imageUrl),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  property.name,
                                  style: theme.textTheme.titleSmall,
                                ),
                                if (address != null && address.isNotEmpty)
                                  Text(
                                    address,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                Text(
                                  property.price > 0
                                      ? '${formatUgx(property.price)} / month'
                                      : 'Contact for rent',
                                  style: theme.textTheme.labelLarge?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (status != null)
                                  Text(
                                    status,
                                    style: theme.textTheme.bodySmall,
                                  ),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right_rounded, size: 20),
                        ],
                      ),
                    ),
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
