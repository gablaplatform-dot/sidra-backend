import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/utils/money.dart';
import '../../core/widgets/async_value_view.dart';
import '../../core/widgets/directory_widgets.dart';
import '../coins/coin_contact_screen.dart';
import 'education_data.dart';

const educationInk = Color(0xFF20234B);
const educationCanvas = Color(0xFFF5F5FA);
const _lavender = Color(0xFFEAE8FF);
const _mint = Color(0xFFDDF4E8);

class EducationIcon extends StatelessWidget {
  const EducationIcon({super.key});

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: _lavender,
      borderRadius: BorderRadius.circular(12),
    ),
    child: const SizedBox.square(
      dimension: 44,
      child: Icon(Icons.school_rounded, color: Color(0xFF5345AC)),
    ),
  );
}

class EducationPhoto extends StatelessWidget {
  const EducationPhoto(this.url, {super.key});
  final String? url;

  @override
  Widget build(BuildContext context) {
    const placeholder = ColoredBox(
      color: _lavender,
      child: Center(
        child: Icon(
          Icons.account_balance_outlined,
          size: 38,
          color: educationInk,
        ),
      ),
    );
    if (url == null) return placeholder;
    return Image.network(
      url!,
      fit: BoxFit.cover,
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : placeholder,
      errorBuilder: (_, _, _) => placeholder,
    );
  }
}

typedef _Filters = ({InstitutionType? type, String location, int? maxCost});
const _noFilters = (type: null, location: '', maxCost: null);

class EducationBrowseScreen extends ConsumerStatefulWidget {
  const EducationBrowseScreen({super.key});

  @override
  ConsumerState<EducationBrowseScreen> createState() =>
      _EducationBrowseScreenState();
}

class _EducationBrowseScreenState extends ConsumerState<EducationBrowseScreen> {
  final _search = TextEditingController();
  final _scroll = ScrollController();
  Timer? _debounce;
  String _query = '';
  int _page = 1;
  _Filters _filters = _noFilters;

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _searchFor(String input) {
    _debounce?.cancel();
    _debounce = Timer(
      input.isEmpty ? Duration.zero : const Duration(milliseconds: 300),
      () {
        setState(() {
          _query = input.trim();
          _page = 1;
        });
      },
    );
  }

  Future<void> _showFilters() async {
    FocusScope.of(context).unfocus();
    final filters = await showModalBottomSheet<_Filters>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _FilterSheet(initial: _filters),
    );
    if (filters == null || !mounted) return;
    setState(() {
      _filters = filters;
      _page = 1;
    });
  }

  void _moveTo(int page) {
    setState(() => _page = page);
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final filterActive = _filters != _noFilters;
    final provider = educationSearchProvider((
      query: _query,
      type: _filters.type,
      location: _filters.location,
      maxCost: _filters.maxCost,
      page: _page,
    ));
    return Scaffold(
      backgroundColor: educationCanvas,
      appBar: AppBar(
        backgroundColor: educationCanvas,
        foregroundColor: educationInk,
        scrolledUnderElevation: 0,
        title: const Text(
          'Education',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: DirectorySearch(
                hint: 'Search schools or courses',
                maxLength: 120,
                controller: _search,
                onChanged: _searchFor,
                onClear: () {
                  _search.clear();
                  _searchFor('');
                },
                trailing: IconButton(
                  tooltip: filterActive
                      ? 'Edit education filters'
                      : 'Filter education',
                  onPressed: _showFilters,
                  style: IconButton.styleFrom(
                    backgroundColor: _lavender,
                    foregroundColor: educationInk,
                  ),
                  icon: Icon(
                    filterActive
                        ? Icons.filter_alt_rounded
                        : Icons.tune_rounded,
                  ),
                ),
              ),
            ),
            if (filterActive)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    if (_filters.type case final type?) _Badge(type.plural),
                    if (_filters.location.isNotEmpty) _Badge(_filters.location),
                    if (_filters.maxCost case final cap?)
                      _Badge('Up to ${formatUgx(cap)}'),
                    TextButton(
                      onPressed: () => setState(() {
                        _filters = _noFilters;
                        _page = 1;
                      }),
                      child: const Text('Clear filters'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: AsyncValueView(
                value: ref.watch(provider),
                onRetry: () => ref.invalidate(provider),
                data: (_, results) => results.items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            _query.isEmpty && !filterActive
                                ? 'No institutions have been published yet.'
                                : 'No matching institutions. Try another search or adjust your filters.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: educationInk),
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () async => ref.refresh(provider.future),
                        child: ListView.separated(
                          controller: _scroll,
                          physics: const AlwaysScrollableScrollPhysics(),
                          keyboardDismissBehavior:
                              ScrollViewKeyboardDismissBehavior.onDrag,
                          padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                          itemCount: results.items.length + 2,
                          separatorBuilder: (_, _) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return Text(
                                '${results.total} ${results.total == 1 ? 'institution' : 'institutions'}',
                                style: const TextStyle(
                                  color: educationInk,
                                  fontWeight: FontWeight.w700,
                                ),
                              );
                            }
                            if (index > results.items.length) {
                              final hasNext =
                                  _page * results.pageSize < results.total;
                              return Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  if (_page > 1)
                                    TextButton(
                                      onPressed: () => _moveTo(_page - 1),
                                      child: const Text('Previous'),
                                    ),
                                  if (hasNext)
                                    TextButton(
                                      onPressed: () => _moveTo(_page + 1),
                                      child: const Text('Next'),
                                    ),
                                ],
                              );
                            }
                            return _InstitutionCard(results.items[index - 1]);
                          },
                        ),
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.label, {this.color = _lavender});
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(right: 6),
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      label,
      style: const TextStyle(
        color: educationInk,
        fontWeight: FontWeight.w700,
        fontSize: 12,
      ),
    ),
  );
}

class _InstitutionCard extends StatelessWidget {
  const _InstitutionCard(this.item);
  final Institution item;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(22),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => context.push('$educationRoot/institution/${item.id}'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (item.photos.isNotEmpty)
            SizedBox(height: 154, child: EducationPhoto(item.photos.first)),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  runSpacing: 6,
                  children: [
                    _Badge(item.type.label),
                    if (item.fromUgx case final price?)
                      _Badge(
                        price == 0
                            ? 'Free courses'
                            : 'From ${formatUgx(price)}',
                        color: _mint,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.name,
                        style: const TextStyle(
                          color: educationInk,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right_rounded,
                      color: educationInk,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  item.address,
                  style: const TextStyle(color: directoryMuted),
                ),
                if (item.courseCount > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${item.courseCount} ${item.courseCount == 1 ? 'course' : 'courses'}',
                    style: const TextStyle(
                      color: educationInk,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.initial});
  final _Filters initial;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  final _form = GlobalKey<FormState>();
  late final _location = TextEditingController(text: widget.initial.location);
  late final _cost = TextEditingController(
    text: widget.initial.maxCost?.toString(),
  );
  late InstitutionType? _type = widget.initial.type;

  @override
  void dispose() {
    _location.dispose();
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      MediaQuery.viewInsetsOf(context).bottom + 24,
    ),
    child: Form(
      key: _form,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Filter education',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 18),
          DropdownButtonFormField<InstitutionType>(
            initialValue: _type,
            hint: const Text('All types'),
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Institution type'),
            items: [
              const DropdownMenuItem(value: null, child: Text('All types')),
              for (final type in InstitutionType.values)
                DropdownMenuItem(value: type, child: Text(type.plural)),
            ],
            onChanged: (value) => _type = value,
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _location,
            maxLength: 120,
            decoration: const InputDecoration(
              labelText: 'Location',
              hintText: 'e.g. Kampala or Ntinda',
              counterText: '',
            ),
          ),
          const SizedBox(height: 14),
          TextFormField(
            controller: _cost,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'Maximum course cost (UGX)',
              hintText: 'Any price',
            ),
            validator: (value) =>
                value!.trim().isEmpty ? null : educationCostError(value),
          ),
          const SizedBox(height: 18),
          FilledButton(
            onPressed: () {
              if (!_form.currentState!.validate()) return;
              Navigator.pop(context, (
                type: _type,
                location: _location.text.trim(),
                maxCost: int.tryParse(_cost.text.trim()),
              ));
            },
            child: const Text('Apply filters'),
          ),
        ],
      ),
    ),
  );
}

String? educationCostError(String? text) {
  final value = int.tryParse(text?.trim() ?? '');
  return value == null || value < 0 || value > 1000000000
      ? 'Enter a whole amount from 0 to 1,000,000,000.'
      : null;
}

class EducationDetailScreen extends ConsumerWidget {
  const EducationDetailScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = educationDetailProvider(id);
    final data = ref.watch(provider);
    return Scaffold(
      backgroundColor: educationCanvas,
      appBar: AppBar(
        backgroundColor: educationCanvas,
        foregroundColor: educationInk,
        title: const Text('Institution'),
      ),
      body: AsyncValueView(
        value: data,
        onRetry: () => ref.invalidate(provider),
        data: (_, institution) => _InstitutionProfile(institution),
      ),
      bottomNavigationBar: data.valueOrNull?.hasContact == true
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: () =>
                      context.push('$educationRoot/institution/$id/contact'),
                  icon: const Icon(Icons.lock_open_rounded),
                  label: const Text('Contact institution'),
                ),
              ),
            )
          : null,
    );
  }
}

class _InstitutionProfile extends StatelessWidget {
  const _InstitutionProfile(this.item);
  final Institution item;

  @override
  Widget build(BuildContext context) => SafeArea(
    top: false,
    child: DefaultTabController(
      length: 3,
      child: NestedScrollView(
        headerSliverBuilder: (_, _) => [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(22),
                child: ColoredBox(
                  color: educationInk,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (item.photos case [final photo, ...])
                        SizedBox(height: 174, child: EducationPhoto(photo)),
                      Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _Badge(item.type.label),
                            const SizedBox(height: 10),
                            Text(
                              item.name,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 26,
                                height: 1.13,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              item.address,
                              style: const TextStyle(color: _lavender),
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
          const SliverToBoxAdapter(
            child: TabBar(
              labelColor: educationInk,
              unselectedLabelColor: directoryMuted,
              tabs: [
                Tab(text: 'Courses'),
                Tab(text: 'Gallery'),
                Tab(text: 'Info'),
              ],
            ),
          ),
        ],
        body: TabBarView(
          children: [
            ListView(
              key: const PageStorageKey('education-courses'),
              padding: const EdgeInsets.all(16),
              children: [
                if (item.courses.isEmpty)
                  const Text(
                    'No courses listed yet.',
                    style: TextStyle(color: educationInk),
                  ),
                for (final course in item.courses)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Material(
                      borderRadius: BorderRadius.circular(15),
                      color: Colors.white,
                      clipBehavior: Clip.antiAlias,
                      child: ExpansionTile(
                        key: PageStorageKey(course.id),
                        tilePadding: const EdgeInsets.symmetric(horizontal: 14),
                        childrenPadding: const EdgeInsets.fromLTRB(
                          14,
                          0,
                          14,
                          14,
                        ),
                        shape: const Border(),
                        collapsedTextColor: educationInk,
                        textColor: educationInk,
                        title: Text(
                          course.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          [
                            course.costUgx == 0
                                ? 'Free'
                                : formatUgx(course.costUgx),
                            ?course.duration,
                          ].join(' · '),
                          style: const TextStyle(color: directoryMuted),
                        ),
                        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            course.description,
                            style: const TextStyle(color: educationInk),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (item.photos.isEmpty)
              const Center(
                child: Text(
                  'No photos yet.',
                  style: TextStyle(color: educationInk),
                ),
              )
            else
              GridView.builder(
                key: const PageStorageKey('education-gallery'),
                padding: const EdgeInsets.all(16),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                ),
                itemCount: item.photos.length,
                itemBuilder: (context, index) => Material(
                  borderRadius: BorderRadius.circular(14),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => showDialog<void>(
                      context: context,
                      builder: (context) => Dialog(
                        child: AspectRatio(
                          aspectRatio: 1,
                          child: InteractiveViewer(
                            child: EducationPhoto(item.photos[index]),
                          ),
                        ),
                      ),
                    ),
                    child: EducationPhoto(item.photos[index]),
                  ),
                ),
              ),
            ListView(
              key: const PageStorageKey('education-info'),
              padding: const EdgeInsets.all(16),
              children: [
                DirectoryPanel(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.info,
                        style: const TextStyle(
                          color: educationInk,
                          height: 1.5,
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        item.address,
                        style: const TextStyle(
                          color: educationInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (item.lat != null && item.lng != null)
                        TextButton.icon(
                          onPressed: () async {
                            final url = Uri.https(
                              'www.google.com',
                              '/maps/search/',
                              {'api': '1', 'query': '${item.lat},${item.lng}'},
                            );
                            bool opened;
                            try {
                              opened = await launchUrl(
                                url,
                                mode: LaunchMode.externalApplication,
                              );
                            } catch (_) {
                              opened = false;
                            }
                            if (!opened && context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Could not open the map.'),
                                ),
                              );
                            }
                          },
                          icon: const Icon(Icons.place_outlined),
                          label: const Text('Open in Maps'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class EducationContactScreen extends StatelessWidget {
  const EducationContactScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context) => CoinContactScreen(
    title: 'Contact institution',
    heading: 'Institution contacts',
    contactDetails: true,
    quote: educationContactProvider(id),
    reveal: (ref, cost) =>
        ref.read(educationRepositoryProvider).reveal(id, cost),
  );
}
