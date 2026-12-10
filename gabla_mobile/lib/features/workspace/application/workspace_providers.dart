import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/network/recent_data.dart';
import '../../auth/application/session_controller.dart';

final workspaceDataProvider = FutureProvider.autoDispose
    .family<dynamic, String>((ref, path) {
      ref.watch(
        sessionControllerProvider.select(
          (session) => session.valueOrNull?.user.id,
        ),
      );
      final api = ref.watch(apiClientProvider);
      return retainRecentData(ref, () => api.get<dynamic>(path));
    });
List<Map<String, dynamic>> workspaceItems(dynamic data) {
  final list = data is List
      ? data
      : data is Map
      ? data['items'] as List? ?? []
      : [];
  return list
      .whereType<Map>()
      .map((v) => Map<String, dynamic>.from(v))
      .toList();
}
