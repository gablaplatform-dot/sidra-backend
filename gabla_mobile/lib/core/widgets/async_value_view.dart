import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../network/api_exception.dart';

/// Renders an [AsyncValue] with a quiet placeholder while loading,
/// a retry-able error view on failure, else the data. Every list/detail
/// screen backed by a `FutureProvider`/`AsyncNotifier` should go through this
/// instead of hand-rolling its own `when(...)`.
class AsyncValueView<T> extends StatelessWidget {
  const AsyncValueView({
    super.key,
    required this.value,
    required this.data,
    this.onRetry,
    this.loading,
  });

  final AsyncValue<T> value;
  final Widget Function(BuildContext context, T data) data;
  final VoidCallback? onRetry;
  final Widget? loading;

  @override
  Widget build(BuildContext context) {
    return value.when(
      data: (d) => data(context, d),
      loading: () => loading ?? const PageLoadingPlaceholder(),
      error: (error, stack) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.error_outline,
                size: 36,
                color: Colors.redAccent,
              ),
              const SizedBox(height: 12),
              Text(
                error is ApiException ? error.message : 'Something went wrong.',
                textAlign: TextAlign.center,
              ),
              if (onRetry != null) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// A static placeholder that leaves navigation and existing controls visible.
class PageLoadingPlaceholder extends StatelessWidget {
  const PageLoadingPlaceholder({
    super.key,
    this.rows = 3,
    this.rowHeight = 64,
    this.color,
  });
  final int rows;
  final double rowHeight;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Loading content',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final available = constraints.maxHeight;
          final rowCount = available.isFinite
              ? (available / (rowHeight + 8)).floor().clamp(0, rows)
              : rows;
          return Padding(
            padding: EdgeInsets.fromLTRB(16, rowCount > 0 ? 8 : 0, 16, 0),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < rowCount; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SizedBox(
                      height: rowHeight,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: color ?? colors.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}
