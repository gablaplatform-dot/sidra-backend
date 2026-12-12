import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../shop/presentation/commerce_widgets.dart';
import 'professional_data.dart';

class ProfessionalsScreen extends ConsumerStatefulWidget {
  const ProfessionalsScreen({super.key});

  @override
  ConsumerState<ProfessionalsScreen> createState() =>
      _ProfessionalsScreenState();
}

class _ProfessionalsScreenState extends ConsumerState<ProfessionalsScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  Timer? _enhanceTimer;
  String _query = '';
  bool _enhance = false;

  void _change(String input) {
    _debounce?.cancel();
    _enhanceTimer?.cancel();
    final query = input.trim();
    setState(() => _enhance = false);
    if (query.isEmpty) {
      setState(() => _query = '');
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 230), () {
      setState(() => _query = query);
    });
    if (query.length >= 3) {
      _enhanceTimer = Timer(const Duration(milliseconds: 850), () {
        setState(() => _enhance = true);
      });
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _enhanceTimer?.cancel();
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final typing = _search.text.trim().isNotEmpty;
    final search = professionalSearchProvider((text: _query, enhance: false));
    final enhanced = _enhance
        ? ref
              .watch(professionalSearchProvider((text: _query, enhance: true)))
              .valueOrNull
        : null;
    final result = ref.watch(search);
    final animation = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 260);
    return Scaffold(
      appBar: AppBar(title: const Text('Professionals')),
      body: SafeArea(
        top: false,
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 28),
          children: [
            AnimatedSize(
              duration: animation,
              curve: Curves.easeInOutCubic,
              alignment: Alignment.topCenter,
              child: typing
                  ? const SizedBox(width: double.infinity)
                  : const _PortraitOrbit(),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              maxLength: 120,
              onChanged: _change,
              onSubmitted: (input) {
                _debounce?.cancel();
                _enhanceTimer?.cancel();
                setState(() {
                  _query = input.trim();
                  _enhance = _query.length >= 3;
                });
              },
              decoration: InputDecoration(
                counterText: '',
                labelText: 'Search professionals',
                hintText: 'Try doctor, legal advice or a name',
                filled: true,
                fillColor: colors.surfaceContainerHighest,
                prefixIcon: Icon(
                  Icons.search_rounded,
                  color: colors.onSurfaceVariant,
                ),
                suffixIcon: typing
                    ? IconButton(
                        tooltip: 'Clear search',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () {
                          _search.clear();
                          _change('');
                        },
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 16),
            AsyncValueView(
              value: enhanced == null ? result : AsyncData(enhanced),
              onRetry: () => ref.invalidate(search),
              data: (context, data) =>
                  _SearchResults(result: data, searching: typing),
            ),
          ],
        ),
      ),
    );
  }
}

class _PortraitOrbit extends StatelessWidget {
  const _PortraitOrbit();

  static const portraits = [
    (asset: 'doctor', title: 'Doctor', x: .18, y: .25, size: 64.0),
    (asset: 'lawyer', title: 'Lawyer', x: .51, y: .18, size: 76.0),
    (asset: 'architect', title: 'Architect', x: .81, y: .29, size: 63.0),
    (asset: 'photographer', title: 'Photographer', x: .19, y: .68, size: 59.0),
    (asset: 'consultant', title: 'Consultant', x: .52, y: .64, size: 78.0),
    (asset: 'engineer', title: 'Engineer', x: .82, y: .72, size: 62.0),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(28),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 22, 20, 2),
            child: Text(
              'Find the right professional',
              style: theme.textTheme.headlineSmall?.copyWith(
                color: colors.onPrimaryContainer,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Explore people and services by expertise.',
              style: TextStyle(color: colors.onPrimaryContainer),
            ),
          ),
          ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final scale = math.min(1.22, width / 350);
                final height = 224 * scale;
                return SizedBox(
                  height: height,
                  width: width,
                  child: Stack(
                    children: [
                      for (final diameter in [110.0, 175.0, 242.0])
                        Center(
                          child: Container(
                            width: diameter * scale,
                            height: diameter * scale,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.onPrimaryContainer.withValues(
                                  alpha: .17,
                                ),
                              ),
                            ),
                          ),
                        ),
                      for (final portrait in portraits)
                        Positioned(
                          left: (portrait.x * width - 54 * scale)
                              .clamp(0, width - 108 * scale)
                              .toDouble(),
                          top: portrait.y * height - portrait.size * scale / 2,
                          width: 108 * scale,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: colors.surface,
                                    width: 2,
                                  ),
                                ),
                                child: ClipOval(
                                  child: Image.asset(
                                    'assets/artwork/profession_${portrait.asset}.webp',
                                    width: portrait.size * scale,
                                    height: portrait.size * scale,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              Transform.translate(
                                offset: const Offset(0, -5),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surface,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      portrait.title,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: colors.onSurface,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchResults extends StatelessWidget {
  const _SearchResults({required this.result, required this.searching});

  final ProfessionalSearch result;
  final bool searching;

  @override
  Widget build(BuildContext context) {
    if (result.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          searching
              ? 'No matches. Try another profession, service or name.'
              : 'Profiles will appear here as providers publish them.',
        ),
      );
    }
    final headings = Theme.of(context).textTheme.titleLarge;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in result.order) ...[
          if (group == 'categories' && result.categories.isNotEmpty) ...[
            Text(
              searching ? 'Professions' : 'Browse by profession',
              style: headings,
            ),
            const SizedBox(height: 8),
            for (final category in result.categories)
              _ResultTile(
                icon: Icons.work_outline_rounded,
                title: category.name,
                subtitle: category.count == 1
                    ? '1 professional'
                    : '${category.count} professionals',
                onTap: () => context.push(
                  Uri(
                    path: '$professionalRoot/directory',
                    queryParameters: {
                      'key': category.key,
                      'name': category.name,
                    },
                  ).toString(),
                ),
              ),
          ],
          if (group == 'professionals' && result.profiles.isNotEmpty) ...[
            Text('Professionals', style: headings),
            const SizedBox(height: 8),
            for (final profile in result.profiles)
              _ResultTile(
                photo: profile.photo,
                title: profile.name,
                subtitle: '${profile.profession} · ${profile.location}',
                onTap: () => context.push(professionalPath(profile.id)),
              ),
          ],
          if (group == 'services' && result.offers.isNotEmpty) ...[
            Text('Services', style: headings),
            const SizedBox(height: 8),
            for (final offer in result.offers)
              _ResultTile(
                photo: offer.photos.firstOrNull,
                title: offer.name,
                subtitle:
                    '${offer.profile!.name} · ${formatUgx(offer.priceUgx)}',
                onTap: () => context.push(
                  Uri(
                    path: professionalPath(offer.profile!.id),
                    queryParameters: {'service': offer.id},
                  ).toString(),
                ),
              ),
          ],
        ],
      ],
    );
  }
}

class _ResultTile extends StatelessWidget {
  const _ResultTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.icon = Icons.person_outline_rounded,
    this.photo,
  });

  final String title, subtitle;
  final VoidCallback onTap;
  final IconData icon;
  final String? photo;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: colors.surfaceContainer,
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: photo == null
            ? CircleAvatar(
                backgroundColor: colors.primaryContainer,
                foregroundColor: colors.onPrimaryContainer,
                child: Icon(icon),
              )
            : ClipOval(
                child: SizedBox.square(
                  dimension: 43,
                  child: CommerceImage(photo),
                ),
              ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

class ProfessionalDirectoryScreen extends ConsumerStatefulWidget {
  const ProfessionalDirectoryScreen({
    super.key,
    required this.profession,
    required this.title,
  });

  final String profession, title;

  @override
  ConsumerState<ProfessionalDirectoryScreen> createState() =>
      _ProfessionalDirectoryScreenState();
}

class _ProfessionalDirectoryScreenState
    extends ConsumerState<ProfessionalDirectoryScreen> {
  int _page = 1;

  @override
  Widget build(BuildContext context) {
    final provider = professionalDirectoryProvider((
      key: widget.profession,
      page: _page,
    ));
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: SafeArea(
        top: false,
        child: AsyncValueView(
          value: ref.watch(provider),
          onRetry: () => ref.invalidate(provider),
          data: (context, data) => data.items.isEmpty
              ? const Center(
                  child: Text('No professionals in this category yet.'),
                )
              : CustomScrollView(
                  key: PageStorageKey((widget.profession, _page)),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                      sliver: SliverGrid.builder(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 12,
                          crossAxisSpacing: 12,
                          mainAxisExtent:
                              218 +
                              math.max(
                                0,
                                MediaQuery.textScalerOf(context).scale(54) - 54,
                              ),
                        ),
                        itemCount: data.items.length,
                        itemBuilder: (context, index) {
                          final profile = data.items[index];
                          return Card(
                            margin: EdgeInsets.zero,
                            elevation: 0,
                            color: colors.surfaceContainer,
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () =>
                                  context.push(professionalPath(profile.id)),
                              child: Column(
                                children: [
                                  Expanded(
                                    child: SizedBox(
                                      width: double.infinity,
                                      child: CommerceImage(profile.photo),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(11),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        Text(
                                          profile.name,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.titleSmall?.copyWith(
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                        Text(
                                          profile.profession,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.labelMedium
                                              ?.copyWith(color: colors.primary),
                                        ),
                                        Text(
                                          profile.location,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: textTheme.bodySmall,
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    if (_page > 1 || data.more)
                      SliverToBoxAdapter(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            TextButton(
                              onPressed: _page > 1
                                  ? () => setState(() => _page--)
                                  : null,
                              child: const Text('Previous'),
                            ),
                            Text('Page $_page'),
                            TextButton(
                              onPressed: data.more
                                  ? () => setState(() => _page++)
                                  : null,
                              child: const Text('Next'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ),
    );
  }
}
