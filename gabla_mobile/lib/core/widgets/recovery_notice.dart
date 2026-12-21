import 'package:flutter/material.dart';

import '../network/api_exception.dart';

/// Inline feedback avoids interrupting navigation or repeatedly opening a dialog.
class RecoveryNotice extends StatelessWidget {
  const RecoveryNotice({
    super.key,
    required this.message,
    this.title = 'Something didn’t load',
    this.icon = Icons.info_outline,
    this.onRetry,
    this.actionLabel = 'Try again',
  });

  factory RecoveryNotice.fromError(Object? error, {VoidCallback? onRetry}) {
    final failure = error is ApiException ? error.failure : null;
    return RecoveryNotice(
      title: switch (failure) {
        ApiFailure.offline => 'Connection lost',
        ApiFailure.timeout => 'Still waiting',
        ApiFailure.service => 'Service unavailable',
        _ => 'Something didn’t load',
      },
      icon: switch (failure) {
        ApiFailure.offline => Icons.wifi_off_rounded,
        ApiFailure.timeout => Icons.schedule_rounded,
        _ => Icons.info_outline,
      },
      message: friendlyErrorMessage(error),
      onRetry: onRetry,
    );
  }

  final String title;
  final String message;
  final IconData icon;
  final VoidCallback? onRetry;
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      liveRegion: true,
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxWidth: 420),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          border: Border.all(color: scheme.outlineVariant),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: scheme.primary, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 3),
                  Text(message, style: Theme.of(context).textTheme.bodyMedium),
                  if (onRetry != null)
                    OutlinedButton(
                      onPressed: onRetry,
                      child: Text(actionLabel),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
