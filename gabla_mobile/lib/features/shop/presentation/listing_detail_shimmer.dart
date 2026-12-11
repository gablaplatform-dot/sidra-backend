import 'package:flutter/material.dart';

import '../../../core/widgets/content_shimmer.dart';

class ListingDetailShimmer extends StatelessWidget {
  const ListingDetailShimmer({super.key, this.feedback});
  final Widget? feedback;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    Widget block({double? height}) => Container(
      height: height,
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
      ),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Listing details'),
        actions: [if (feedback case final widget?) widget],
      ),
      body: Semantics(
        label: 'Loading listing details',
        child: ContentShimmer(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
            children: [
              AspectRatio(aspectRatio: 1.1, child: block()),
              const SizedBox(height: 24),
              for (final (width, height) in [
                (.72, 24.0),
                (.43, 16.0),
                (1.0, 14.0),
                (.86, 14.0),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: width,
                    child: block(height: height),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
