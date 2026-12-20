import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../../core/widgets/directory_widgets.dart';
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
    return Theme(
      data: ThemeData.light(),
      child: Scaffold(
        backgroundColor: directoryCanvas,
        appBar: AppBar(
          title: const Text(
            'Professionals',
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 19,
              fontWeight: FontWeight.w700,
            ),
          ),
          backgroundColor: directoryCanvas,
          foregroundColor: directoryInk,
          scrolledUnderElevation: 0,
          systemOverlayStyle: SystemUiOverlayStyle.dark.copyWith(
            systemNavigationBarColor: directoryCanvas,
            systemNavigationBarIconBrightness: Brightness.dark,
          ),
        ),
        body: SafeArea(
          top: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 14),
                child: DirectorySearch(
                  hint: 'Search professionals',
                  controller: _search,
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
                  onClear: () {
                    _search.clear();
                    _change('');
                  },
                ),
              ),
              Expanded(
                child: ListView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  children: [
                    AnimatedSize(
                      duration: animation,
                      curve: Curves.easeInOutCubic,
                      alignment: Alignment.topCenter,
                      child: typing
                          ? const SizedBox(width: double.infinity)
                          : const Padding(
                              padding: EdgeInsets.only(bottom: 14),
                              child: _PortraitOrbit(),
                            ),
                    ),
                    AsyncValueView(
                      value: enhanced == null ? result : AsyncData(enhanced),
                      onRetry: () => ref.invalidate(search),
                      loading: const PageLoadingPlaceholder(
                        color: directoryPanel,
                      ),
                      data: (context, data) => _SearchResults(
                        key: ValueKey(_query),
                        result: data,
                        searching: typing,
                        animationDuration: animation,
                      ),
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
    return Container(
      decoration: BoxDecoration(
        color: directoryPanel,
        borderRadius: BorderRadius.circular(22),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 22, 20, 2),
            child: Text(
              'Find the right professional',
              style: TextStyle(
                fontFamily: 'Inter',
                color: directoryInk,
                fontSize: 23,
                fontWeight: FontWeight.w700,
                letterSpacing: -.75,
              ),
            ),
          ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 20),
            child: Text(
              'Explore people and services by expertise.',
              style: TextStyle(
                fontFamily: 'Inter',
                color: directoryMuted,
                fontSize: 13,
              ),
            ),
          ),
          ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.maxWidth;
                final scale = math.min(1.22, width / 350);
                final height = 210 * scale;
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
                              border: Border.all(color: directoryControl),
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
                                    color: Colors.white,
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
                                    color: Colors.white,
                                    borderRadius: BorderRadius.circular(20),
                                  ),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      portrait.title,
                                      style: const TextStyle(
                                        fontFamily: 'Inter',
                                        color: directoryInk,
                                        fontSize: 10,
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

class _SearchResults extends StatefulWidget {
  const _SearchResults({
    super.key,
    required this.result,
    required this.searching,
    required this.animationDuration,
  });

  final ProfessionalSearch result;
  final bool searching;
  final Duration animationDuration;

  @override
  State<_SearchResults> createState() => _SearchResultsState();
}

class _SearchResultsState extends State<_SearchResults> {
  final _collapsed = <String>{};

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    if (result.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          widget.searching
              ? 'No matches. Try another profession, service or name.'
              : 'Profiles will appear here as providers publish them.',
          style: const TextStyle(fontFamily: 'Inter', color: directoryMuted),
        ),
      );
    }
    final groups = {
      'categories': (
        title: widget.searching ? 'Professions' : 'Browse by profession',
        rows: <Widget>[
          for (final category in result.categories)
            DirectoryRow(
              leading: _ProfessionIcon(profession: category.name),
              title: category.name,
              subtitle: category.count == 1
                  ? '1 professional'
                  : '${category.count} professionals',
              onTap: () => context.push(
                Uri(
                  path: '$professionalRoot/directory',
                  queryParameters: {'key': category.key, 'name': category.name},
                ).toString(),
              ),
            ),
        ],
      ),
      'professionals': (
        title: 'Professionals',
        rows: <Widget>[
          for (final profile in result.profiles)
            DirectoryRow(
              leading: ClipOval(child: CommerceImage(profile.photo)),
              title: profile.name,
              subtitle: '${profile.profession} · ${profile.location}',
              onTap: () => context.push(professionalPath(profile.id)),
            ),
        ],
      ),
      'services': (
        title: 'Services',
        rows: <Widget>[
          for (final offer in result.offers)
            DirectoryRow(
              leading: ClipOval(child: CommerceImage(offer.photos.firstOrNull)),
              title: offer.name,
              subtitle: '${offer.profile!.name} · ${formatUgx(offer.priceUgx)}',
              onTap: () => context.push(
                Uri(
                  path: professionalPath(offer.profile!.id),
                  queryParameters: {'service': offer.id},
                ).toString(),
              ),
            ),
        ],
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final group in result.order)
          if (groups[group] case final section? when section.rows.isNotEmpty)
            Padding(
              key: ValueKey(group),
              padding: const EdgeInsets.only(bottom: 14),
              child: DirectorySection(
                title: section.title,
                rows: section.rows,
                expanded: !_collapsed.contains(group),
                animationDuration: widget.animationDuration,
                onToggle: () => setState(() {
                  if (!_collapsed.remove(group)) _collapsed.add(group);
                }),
              ),
            ),
      ],
    );
  }
}

class _ProfessionIcon extends StatelessWidget {
  const _ProfessionIcon({required this.profession});

  final String profession;

  @override
  Widget build(BuildContext context) {
    final (icon, fill, ink) = switch (profession.toLowerCase()) {
      'architect' => (
        Icons.architecture_rounded,
        const Color(0xFFE5DEFF),
        const Color(0xFF5037A3),
      ),
      'doctor' => (
        Icons.medical_services_rounded,
        const Color(0xFFD9F4EE),
        const Color(0xFF006C58),
      ),
      'lawyer' => (
        Icons.gavel_rounded,
        const Color(0xFFFFEBCB),
        const Color(0xFF80500C),
      ),
      'photographer' => (
        Icons.camera_alt_rounded,
        const Color(0xFFDDEAFF),
        const Color(0xFF25569A),
      ),
      _ => (
        Icons.work_rounded,
        const Color(0xFFF7DFED),
        const Color(0xFF873F70),
      ),
    };
    return CircleAvatar(
      backgroundColor: fill,
      foregroundColor: ink,
      child: Icon(icon, size: 22),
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
  late ProfessionalDirectoryVisit _visit;

  @override
  void initState() {
    super.initState();
    _startVisit();
  }

  @override
  void didUpdateWidget(covariant ProfessionalDirectoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profession != widget.profession) _startVisit();
  }

  void _startVisit() {
    final visits = ref.read(professionalDirectoryVisitsProvider);
    final key = widget.profession.trim().toLowerCase();
    final previous = visits[key];
    _visit = (
      seed: previous?.seed ?? math.Random().nextInt(0x80000000),
      rotation: previous == null ? 0 : (previous.rotation + 1) % 0x80000000,
    );
    visits[key] = _visit;
    _page = 1;
  }

  @override
  Widget build(BuildContext context) {
    final provider = professionalDirectoryProvider((
      key: widget.profession,
      page: _page,
      visit: _visit,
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
