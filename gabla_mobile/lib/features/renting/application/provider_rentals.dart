import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../workspace/application/workspace_providers.dart';

final providerRentalCategoryProvider =
    FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
      final api = ref.watch(apiClientProvider);
      final categories = await api.getList('/service-categories/mine');
      return workspaceItems(
        categories,
      ).where((category) => category['name'] == 'Renting').firstOrNull;
    });

final providerRentalsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final api = ref.watch(apiClientProvider);
      final category = await ref.watch(providerRentalCategoryProvider.future);
      if (category == null) return [];
      final rentals = <String, Map<String, dynamic>>{};
      const limit = 100;
      for (var page = 1; ; page++) {
        final data = await api.get<Map<String, dynamic>>(
          '/listings/me',
          query: {'type': 'service', 'page': page, 'limit': limit},
        );
        final rows = workspaceItems(data);
        for (final row in rows) {
          final id = row['id'];
          if (row['serviceCategoryId'] == category['id'] && id is String) {
            rentals[id] = row;
          }
        }
        final total = data['total'] as num?;
        if (rows.length < limit || (total != null && page * limit >= total)) {
          return rentals.values.toList(growable: false);
        }
      }
    });
