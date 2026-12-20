import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../shop/domain/product.dart';
import '../../../shop/domain/product_navigation.dart';
import '../../../shop/presentation/commerce_widgets.dart';
import '../renting_design.dart';

/// The Renting module's own listing card - a photo with a price badge
/// scrimmed into its bottom edge, a save button, then the facts a renter
/// scans first (bed/bath/type, neighbourhood, distance).
class PropertyCard extends StatefulWidget {
  const PropertyCard({super.key, required this.property, this.listView = false});
  final Product property;
  final bool listView;
  @override
  State<PropertyCard> createState() => _PropertyCardState();
}

class _PropertyCardState extends State<PropertyCard> {
  bool _saved = false;
  final Object _heroTag = Object();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final p = widget.property;
    final cf = p.customFields;
    final beds = cf['bedrooms'];
    final baths = cf['bathrooms'];
    final propertyType = cf['propertyType'] as String?;
    final neighbourhood = (cf['neighbourhood'] as String?) ?? p.district;

    final photo = ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: Stack(
        fit: StackFit.expand,
        children: [
          CommerceImage(p.imageUrl),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 22, 12, 10),
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, Color(0xCC000000)],
                ),
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      shortUgx(p.price),
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                      ),
                    ),
                    const Text(
                      ' /mo',
                      style: TextStyle(color: Colors.white70, fontSize: 11, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (propertyType != null)
            Positioned(
              left: 10,
              top: 10,
              child: _Pill(propertyType, color: RentingColors.accent),
            ),
          Positioned(
            right: 8,
            top: 8,
            child: GestureDetector(
              onTap: () => setState(() => _saved = !_saved),
              child: Container(
                padding: const EdgeInsets.all(7),
                decoration: const BoxDecoration(
                  color: Color(0x80000000),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  _saved ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                  size: 16,
                  color: _saved ? RentingColors.accent : Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );

    final info = Padding(
      padding: const EdgeInsets.fromLTRB(2, 10, 2, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            p.name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 14,
              height: 1.2,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Icon(Icons.location_on_outlined, size: 13, color: colors.onSurfaceVariant),
              const SizedBox(width: 3),
              Expanded(
                child: Text(
                  [
                    ?neighbourhood,
                    if (p.distanceKm != null) '${p.distanceKm!.toStringAsFixed(1)} km',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: colors.onSurfaceVariant),
                ),
              ),
            ],
          ),
          if (beds != null || baths != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                if (beds != null) _FactChip(Icons.bed_outlined, '$beds'),
                if (beds != null && baths != null) const SizedBox(width: 10),
                if (baths != null) _FactChip(Icons.bathtub_outlined, '$baths'),
              ],
            ),
          ],
        ],
      ),
    );

    void open() => context.push(
      '/shop/product/${p.id}',
      extra: ProductNavigation(product: p, heroTag: _heroTag),
    );

    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: open,
      child: widget.listView
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 120, height: 120, child: photo),
                const SizedBox(width: 12),
                Expanded(child: info),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [AspectRatio(aspectRatio: 1.25, child: photo), info],
            ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill(this.label, {required this.color});
  final String label;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
    child: Text(
      label,
      style: const TextStyle(color: RentingColors.ink, fontSize: 10.5, fontWeight: FontWeight.w800),
    ),
  );
}

class _FactChip extends StatelessWidget {
  const _FactChip(this.icon, this.label);
  final IconData icon;
  final String label;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 14, color: RentingColors.accentDark),
      const SizedBox(width: 3),
      Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
    ],
  );
}
