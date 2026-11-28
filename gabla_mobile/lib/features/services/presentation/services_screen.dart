import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../core/theme/style_tokens.dart';

/// One dedicated module per row, not a category directory: each service on Gabla is its own
/// purpose-built experience (Renting is the first), not a generic listing+booking template.
/// Add the next module here as it ships.
const _modules = [
  (
    name: 'Renting',
    subtitle: 'Find a house, post your property',
    icon: Icons.house_outlined,
    route: '/services/renting',
  ),
];

/// The Services tab: a short list of dedicated service modules (just "Renting" today, more to
/// come) rather than the old generic category-directory + booking browse experience.
class ServicesScreen extends StatelessWidget {
  const ServicesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final tokens = Theme.of(context).extension<StyleTokens>()!;
    return Scaffold(
      appBar: AppBar(title: const Text('Services')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          children: [
            const Text('A dedicated experience for each kind of service.'),
            const SizedBox(height: 20),
            for (final m in _modules)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: _ModuleTile(
                  name: m.name,
                  subtitle: m.subtitle,
                  icon: m.icon,
                  radius: tokens.cardRadius,
                  onTap: () => context.push(m.route),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _ModuleTile extends StatelessWidget {
  const _ModuleTile({
    required this.name,
    required this.subtitle,
    required this.icon,
    required this.radius,
    required this.onTap,
  });
  final String name, subtitle;
  final IconData icon;
  final double radius;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Material(
      color: c.primaryContainer,
      borderRadius: BorderRadius.circular(radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(radius),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Row(
            children: [
              CircleAvatar(
                radius: 26,
                backgroundColor: c.onPrimaryContainer.withValues(alpha: .1),
                child: Icon(icon, color: c.onPrimaryContainer),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: c.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      style: TextStyle(color: c.onPrimaryContainer.withValues(alpha: .8)),
                    ),
                  ],
                ),
              ),
              Icon(Icons.arrow_forward_ios_rounded, size: 16, color: c.onPrimaryContainer),
            ],
          ),
        ),
      ),
    );
  }
}
