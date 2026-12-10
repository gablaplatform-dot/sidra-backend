import 'package:flutter/material.dart';

import '../theme/form_style.dart';

/// Shared layout for multi-step forms. The caller owns fields and navigation.
class FormWizard extends StatelessWidget {
  const FormWizard({
    super.key,
    required this.step,
    required this.totalSteps,
    required this.title,
    required this.description,
    required this.children,
    required this.actionLabel,
    required this.onNext,
    this.onBack,
    this.busy = false,
    this.error,
  });

  final int step, totalSteps;
  final String title, description, actionLabel;
  final List<Widget> children;
  final VoidCallback onNext;
  final VoidCallback? onBack;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) =>
      GablaFormSurface(child: Builder(builder: _buildCard));

  Widget _buildCard(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ColoredBox(
      color: GablaFormSurface.canvas,
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Material(
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(30),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            'Step ${step + 1} of $totalSteps',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          LinearProgressIndicator(
                            value: (step + 1) / totalSteps,
                            minHeight: 4,
                            borderRadius: const BorderRadius.all(
                              Radius.circular(2),
                            ),
                            color: colors.primary,
                            backgroundColor: colors.surfaceContainerHighest,
                          ),
                        ],
                      ),
                    ),
                    Flexible(
                      child: SingleChildScrollView(
                        key: ValueKey(step),
                        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Semantics(
                              header: true,
                              child: Text(
                                title,
                                style: theme.textTheme.headlineSmall,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              description,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                            if (children.isNotEmpty) const SizedBox(height: 20),
                            ...children,
                          ],
                        ),
                      ),
                    ),
                    if (error != null)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Semantics(
                          liveRegion: true,
                          child: Text(
                            error!,
                            style: TextStyle(color: colors.error),
                          ),
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          if (onBack != null) ...[
                            Flexible(
                              child: OutlinedButton(
                                onPressed: busy ? null : onBack,
                                child: const Text('Back'),
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Flexible(
                            child: FilledButton(
                              onPressed: busy ? null : onNext,
                              child: Text(actionLabel),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
