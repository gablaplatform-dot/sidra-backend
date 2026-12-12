import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../widgets/directory_widgets.dart';
import '../motion/design_transitions.dart';
import '../theme/app_theme_style.dart';
import '../theme/font_group.dart';
import '../../features/provider/domain/provider_summary.dart';
import '../../features/shop/domain/product.dart';
import '../../features/shop/presentation/commerce_widgets.dart';
import '../utils/money.dart';

class DiscoveryHeader extends ConsumerWidget {
  const DiscoveryHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.eyebrow = 'GABLA / DISCOVER',
    this.artwork = 'services',
    this.child,
  });
  final String title, subtitle, eyebrow, artwork;
  final Widget? child;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = commerceStyle(ref), c = Theme.of(context).colorScheme;
    final words = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          eyebrow,
          style: TextStyle(
            fontSize: 9,
            letterSpacing: 2,
            color: style == AppThemeStyle.discover ? Colors.white70 : c.primary,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          title,
          style: AppTypography.of(context).display(
            size: style == AppThemeStyle.editorial ? 38 : 32,
            color: style == AppThemeStyle.discover ? Colors.white : c.onSurface,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          subtitle,
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: style == AppThemeStyle.discover
                ? Colors.white70
                : c.onSurfaceVariant,
          ),
        ),
      ],
    );
    final image = Image.asset('assets/artwork/$artwork.jpg', fit: BoxFit.cover);
    return DesignEntrance(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          switch (style) {
            AppThemeStyle.discover => ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: Stack(
                children: [
                  SizedBox(height: 270, width: double.infinity, child: image),
                  const Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.black87, Colors.transparent],
                        ),
                      ),
                    ),
                  ),
                  Padding(padding: const EdgeInsets.all(24), child: words),
                ],
              ),
            ),
            AppThemeStyle.editorial => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                words,
                const Divider(height: 28),
                ClipRRect(
                  borderRadius: BorderRadius.circular(5),
                  child: SizedBox(height: 140, child: image),
                ),
              ],
            ),
            AppThemeStyle.cinematic => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                words,
                const SizedBox(height: 22),
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox(height: 180, child: image),
                ),
              ],
            ),
            AppThemeStyle.orbit => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                words,
                const SizedBox(height: 18),
                Center(
                  child: ClipOval(
                    child: SizedBox(width: 240, height: 170, child: image),
                  ),
                ),
              ],
            ),
            _ => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(24),
                  child: SizedBox(height: 170, child: image),
                ),
                const SizedBox(height: 22),
                words,
              ],
            ),
          },
          if (child != null)
            Padding(padding: const EdgeInsets.only(top: 20), child: child!),
        ],
      ),
    );
  }
}

class ProviderDiscoveryCard extends StatelessWidget {
  const ProviderDiscoveryCard({super.key, required this.provider});
  final ProviderSummary provider;

  @override
  Widget build(BuildContext context) => DirectoryListTile(
    leading: provider.logoUrl == null
        ? CircleAvatar(
            backgroundColor: const Color(0xFFDDEAFF),
            foregroundColor: const Color(0xFF25569A),
            child: Text(
              provider.businessName.isEmpty ? 'G' : provider.businessName[0],
            ),
          )
        : ClipOval(
            child: SizedBox.square(
              dimension: 44,
              child: CommerceImage(provider.logoUrl),
            ),
          ),
    title: Text(provider.businessName),
    subtitle: Text(
      [
        if (provider.district != null) provider.district!,
        provider.ratingCount > 0
            ? '★ ${provider.rating?.toStringAsFixed(1) ?? '—'} · ${provider.ratingCount} reviews'
            : 'New on Gabla',
      ].join(' · '),
    ),
    onTap: () => context.push('/provider/${provider.id}'),
  );
}

class ListingDiscoveryCard extends StatelessWidget {
  const ListingDiscoveryCard({super.key, required this.product});
  final Product product;

  @override
  Widget build(BuildContext context) => DirectoryListTile(
    leading: ClipRRect(
      borderRadius: BorderRadius.circular(9),
      child: SizedBox.square(
        dimension: 44,
        child: CommerceImage(product.imageUrl),
      ),
    ),
    title: Text(product.name),
    subtitle: Text(
      [
        if (product.providerName != null) product.providerName!,
        product.price > 0
            ? '${formatUgx(product.price)}${product.bookable ? ' / ${product.booking?.unit.name ?? 'booking'}' : ''}'
            : 'Ask for a quote',
        if (product.bookable) 'Book online',
      ].join(' · '),
    ),
    onTap: () => context.push('/shop/product/${product.id}'),
  );
}
