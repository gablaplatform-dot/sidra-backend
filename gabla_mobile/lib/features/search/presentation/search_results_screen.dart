import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/directory_widgets.dart';
import '../../../core/discovery/discovery_widgets.dart';
import '../../../core/widgets/async_value_view.dart';
import '../../../core/widgets/recovery_notice.dart';
import '../../shop/presentation/commerce_widgets.dart';
import '../../shop/application/commerce_providers.dart';
import '../application/search_providers.dart';

class SearchResultsScreen extends ConsumerStatefulWidget {
  const SearchResultsScreen({super.key, this.initialQuery});
  final String? initialQuery;
  @override
  ConsumerState<SearchResultsScreen> createState() =>
      _SearchResultsScreenState();
}

class _SearchResultsScreenState extends ConsumerState<SearchResultsScreen> {
  late final _controller = TextEditingController(
    text: widget.initialQuery ?? '',
  );
  late String _query = widget.initialQuery ?? '';
  String _tab = 'All';
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _search() {
    final next = _controller.text.trim();
    FocusScope.of(context).unfocus();
    if (next == _query) {
      if (next.isNotEmpty) _retry();
      return;
    }
    setState(() => _query = next);
    if (next.isNotEmpty) {
      trackCommerce(ref, {'type': 'search', 'query': next});
    }
  }

  void _retry() {
    final provider = searchResultsProvider(_query);
    if (!ref.read(provider).isLoading) ref.invalidate(provider);
  }

  @override
  Widget build(BuildContext context) {
    final result = ref.watch(searchResultsProvider(_query));
    final previous = result.valueOrNull;
    final showingPrevious = previous != null &&
        !previous.isEmpty &&
        (result.isLoading || result.hasError);
    return Scaffold(
      appBar: const CommerceAppBar(title: 'Find it on Gabla'),
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          DirectorySearch(
            controller: _controller,
            autofocus: _query.isEmpty,
            hint: 'Products, services or businesses',
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _search(),
            onClear: () {
              _controller.clear();
              _search();
            },
            trailing: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: IconButton(
                tooltip: 'Search',
                style: IconButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: directoryInk,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                onPressed: _search,
                icon: const Icon(Icons.arrow_forward, size: 20),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (_query.isEmpty) ...[
            const DiscoveryHeader(
              title: 'What are you\nlooking for?',
              subtitle:
                  'Discover a good find, a trusted professional, or a business nearby.',
            ),
            const CommerceTitle('Start exploring'),
            DirectoryPanel(
              child: Column(
                children: [
                  for (final item in [
                    ('Shop products', '/shop', Icons.shopping_bag_outlined),
                    (
                      'Explore services',
                      '/services',
                      Icons.design_services_outlined,
                    ),
                    ('Search nearby', '/nearby', Icons.map_outlined),
                  ])
                    DirectoryListTile(
                      leading: Icon(item.$3),
                      title: Text(item.$1),
                      onTap: () => context.push(item.$2),
                    ),
                ],
              ),
            ),
          ] else ...[
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final tab in [
                    'All',
                    'Products',
                    'Services',
                    'Providers',
                    'Categories',
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(tab),
                        selected: _tab == tab,
                        onSelected: (_) => setState(() => _tab = tab),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (showingPrevious && result.isLoading)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: LinearProgressIndicator(semanticsLabel: 'Refreshing results'),
              ),
            if (showingPrevious && result.hasError && !result.isLoading)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: RecoveryNotice.fromError(result.error, onRetry: _retry),
              ),
            AsyncValueView<SearchResult>(
              value: showingPrevious
                  ? AsyncData(previous)
                  : result,
              onRetry: _retry,
              data: (context, r) {
                final listings = r.listings
                    .where(
                      (p) =>
                          _tab == 'All' ||
                          (_tab == 'Products' && p.type == 'product') ||
                          (_tab == 'Services' && p.type == 'service'),
                    )
                    .toList();
                final providers = _tab == 'All' || _tab == 'Providers'
                    ? r.providers
                    : r.providers.take(0).toList();
                final categories = _tab == 'All' || _tab == 'Categories'
                    ? r.categories
                    : r.categories.take(0).toList();
                if (listings.isEmpty && providers.isEmpty && categories.isEmpty)
                  return CommerceEmpty(
                    title: 'No results found',
                    message:
                        'No matches for “$_query” in this section. Try a broader term.',
                    action: 'Browse services',
                    onAction: () => context.push('/services'),
                    icon: Icons.search_off,
                  );
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (categories.isNotEmpty) ...[
                      const CommerceTitle('Categories'),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final c in categories)
                            ActionChip(
                              label: Text(c.name),
                              onPressed: () =>
                                  context.push('/category/${c.id}'),
                            ),
                        ],
                      ),
                    ],
                    if (providers.isNotEmpty) ...[
                      const CommerceTitle('Businesses & professionals'),
                      for (final p in providers)
                        ProviderDiscoveryCard(provider: p),
                    ],
                    if (listings.isNotEmpty) ...[
                      const CommerceTitle('Products & services'),
                      for (final p in listings)
                        ListingDiscoveryCard(product: p),
                    ],
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }
}
