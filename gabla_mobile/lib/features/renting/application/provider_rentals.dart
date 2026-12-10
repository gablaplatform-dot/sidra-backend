import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/network/recent_data.dart';
import '../../auth/application/session_controller.dart';
import '../../workspace/application/workspace_providers.dart';

final providerRentalCategoryProvider =
    FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
      ref.watch(
        sessionControllerProvider.select(
          (session) => session.valueOrNull?.user.id,
        ),
      );
      final api = ref.watch(apiClientProvider);
      final categories = await retainRecentData(
        ref,
        () => api.getList('/service-categories/mine'),
      );
      return workspaceItems(
        categories,
      ).where((category) => category['name'] == 'Renting').firstOrNull;
    });

final providerRentalsProvider =
    FutureProvider.autoDispose<List<Map<String, dynamic>>>((ref) async {
      final api = ref.watch(apiClientProvider);
      final categoryRequest = ref.watch(providerRentalCategoryProvider.future);
      return retainRecentData(ref, () async {
        final category = await categoryRequest;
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
    });
