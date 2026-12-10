import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Retain recently visited pages in memory. Explicit invalidation still
/// reloads the request, and provider dependencies still reset on account changes.
Future<T> retainRecentData<T>(Ref ref, Future<T> Function() load) async {
  final link = ref.keepAlive();
  Timer? timer;
  ref.onCancel(() {
    timer?.cancel();
    timer = Timer(const Duration(minutes: 2), link.close);
  });
  ref.onResume(() => timer?.cancel());
  ref.onDispose(() => timer?.cancel());
  try {
    return await load();
  } catch (_) {
    link.close();
    rethrow;
  }
}
