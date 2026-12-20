import '../../../core/network/api_exception.dart';
import '../../../core/widgets/page_band.dart';
import '../../settings/application/theme_controller.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/theme/app_theme_style.dart';
import '../../../core/theme/font_group.dart';
import '../../../core/network/network_providers.dart';
import '../../auth/application/session_controller.dart';
import '../../ride/application/ride_providers.dart';
import '../application/commerce_providers.dart';
import '../domain/browse_query.dart';
import '../domain/product.dart';
import 'commerce_widgets.dart';
import 'product_layout.dart';

const shopSortLabels = {
  'featured': 'Recommended',
  'newest': 'Newest first',
  'price_asc': 'Price: low to high',
  'price_desc': 'Price: high to low',
  'bestsellers': 'Best sellers',
};
final providerShopCategoriesProvider =
    FutureProvider.family<List<dynamic>, String>(
      (ref, id) => ref
          .watch(apiClientProvider)
          .getList('/shop-categories/provider/${Uri.encodeComponent(id)}'),
    );

class ShopBrowseScreen extends ConsumerStatefulWidget {
  const ShopBrowseScreen({
    super.key,
    this.categoryId,
    this.providerId,
    this.collection = 'all',
    this.kind = 'product',
    this.parameters = const {},
    this.storefrontHeader,
    this.storefrontTabs,
    this.storefrontFooter,
    this.storefrontName,
    this.onStorefrontRefresh,
  });
  final String? categoryId, providerId, storefrontName;
  final Widget? storefrontHeader, storefrontTabs, storefrontFooter;
  final Future<void> Function()? onStorefrontRefresh;
  final String collection, kind;
  final Map<String, String> parameters;
  @override
  ConsumerState<ShopBrowseScreen> createState() => _ShopBrowseScreenState();
}

class _ShopBrowseScreenState extends ConsumerState<ShopBrowseScreen> {
  late BrowseQuery _query;
  final _controlsKey = GlobalKey();
  final _search = TextEditingController();
  final _resultsScroll = ScrollController();
  bool _uriRead = false;
  bool _list = false;
  bool _searchOpen = false;
  String? _notice;
  @override
  void initState() {
    super.initState();
    final p = widget.parameters;
    Map<String, List<String>> attrs = {};
    try {
      if (p['attrs'] != null)
        attrs = (jsonDecode(p['attrs']!) as Map).map(
          (k, v) => MapEntry(k.toString(), List<String>.from(v)),
        );
    } catch (_) {}
    _query = BrowseQuery(
      categoryId: widget.categoryId ?? p['cat'],
      shopCategoryId: p['shopCat'],
      providerId: widget.providerId,
      collection: widget.collection,
      kind: widget.kind,
      q: p['q'] ?? '',
      sort:
          p['sort'] ??
          (widget.collection == 'new'
              ? 'newest'
              : widget.collection == 'bestsellers'
              ? 'bestsellers'
              : 'featured'),
      district: p['district'] ?? '',
      min: double.tryParse(p['min'] ?? ''),
      max: double.tryParse(p['max'] ?? ''),
      discount: p['discount'] == '1',
      everywhere: p['loc'] == 'all',
      country: p['country'] ?? '',
      culture: p['culture'] ?? '',
      attrs: attrs,
      page: int.tryParse(p['page'] ?? '') ?? 1,
    );
    _search.text = _query.q;
    _searchOpen = _query.q.isNotEmpty;
    _restore();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (p['near'] == '1') _loadNear();
      if (widget.categoryId != null && widget.kind == 'product')
        trackCommerce(ref, {
          'type': 'category',
          'productCategoryId': widget.categoryId,
        });
    });
  }

  Future<void> _loadNear() async {
    try {
      final point = await ref
          .read(deviceLocationServiceProvider)
          .currentLocation();
      if (mounted)
        setState(
          () => _query = _query
              .copyWith(clearLocation: true)
              .copyWith(lat: point.lat, lng: point.lng),
        );
    } catch (_) {
      if (mounted)
        setState(() {
          _query = _query.copyWith(clearLocation: true, everywhere: true);
          _notice = 'Location unavailable. Showing results across Uganda.';
        });
    }
  }

  Future<void> _restore() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(
      () => _list =
          prefs.getBool('gabla_shop_list') ??
          (ref.read(themeControllerProvider).style == AppThemeStyle.editorial),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_uriRead) return;
    _uriRead = true;
    if (widget.parameters.keys.any((key) => key.startsWith('a.')) &&
        GoRouter.maybeOf(context) != null) {
      final all = GoRouterState.of(context).uri.queryParametersAll;
      final attrs = <String, List<String>>{};
      for (final e in all.entries) {
        if (e.key.startsWith('a.')) attrs[e.key.substring(2)] = e.value;
      }
      if (attrs.isNotEmpty)
        _query = _query.copyWith(attrs: attrs, page: _query.page);
    }
  }

  @override
  void dispose() {
    _resultsScroll.dispose();
    _search.dispose();
    super.dispose();
  }

  void _change(BrowseQuery q) {
    final previous = _query;
    ModalRoute.of(context)?.addLocalHistoryEntry(
      LocalHistoryEntry(
        onRemove: () {
          if (mounted)
            setState(() {
              _query = previous;
              _search.text = previous.q;
            });
        },
      ),
    );
    setState(() => _query = q);
    final controls = _controlsKey.currentContext;
    if (widget.storefrontHeader != null && controls != null) {
      Scrollable.ensureVisible(
        controls,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 280),
      );
    } else if (_resultsScroll.hasClients) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _resultsScroll.jumpTo(0);
      } else {
        _resultsScroll.animateTo(
          0,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  Future<void> _filters() async {
    final style = ref.read(themeControllerProvider).style;
    final reduced = MediaQuery.disableAnimationsOf(context);
    final BrowseQuery? result;
    if (style == AppThemeStyle.gabla || style == AppThemeStyle.discover) {
      result = await showModalBottomSheet<BrowseQuery>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(style == AppThemeStyle.discover ? 32 : 20),
          ),
        ),
        builder: (_) => FractionallySizedBox(
          heightFactor: .94,
          child: ShopFilterSheet(query: _query),
        ),
      );
    } else {
      result = await showGeneralDialog<BrowseQuery>(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Dismiss filters',
        barrierColor: Colors.black54,
        transitionDuration: Duration(milliseconds: reduced ? 0 : 420),
        pageBuilder: (context, _, _) => SafeArea(
          child: Align(
            alignment: style == AppThemeStyle.editorial
                ? Alignment.centerRight
                : Alignment.center,
            child: FractionallySizedBox(
              widthFactor: style == AppThemeStyle.editorial ? .96 : .94,
              heightFactor: .94,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                clipBehavior: Clip.antiAlias,
                borderRadius: BorderRadius.circular(commerceRadius(style)),
                child: Padding(
                  padding: const EdgeInsets.only(top: 20),
                  child: ShopFilterSheet(query: _query),
                ),
              ),
            ),
          ),
        ),
        transitionBuilder: (context, animation, secondary, child) {
          if (reduced) return child;
          final eased = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          if (style == AppThemeStyle.editorial)
            return SlideTransition(
              position: Tween(
                begin: const Offset(1, 0),
                end: Offset.zero,
              ).animate(eased),
              child: child,
            );
          return FadeTransition(
            opacity: eased,
            child: ScaleTransition(
              alignment: style == AppThemeStyle.orbit
                  ? Alignment.bottomRight
                  : Alignment.center,
              scale: Tween(
                begin: style == AppThemeStyle.orbit ? .82 : 1.04,
                end: 1.0,
              ).animate(eased),
              child: child,
            ),
          );
        },
      );
    }
    if (!mounted || result == null) return;
    _change(result);
  }

  /// A compact round icon button - search, filters and sort used to each sit
  /// behind a labelled control (a full-width field, a "Filters" button, a
  /// sort chip), which ate a few rows of vertical space even when nothing
  /// was active. Collapsed to icons; tapping search "sketches out" into the
  /// real field with a short size transition when motion is enabled.
  Widget _iconAction({
    required IconData icon,
    required String tooltip,
    VoidCallback? onTap,
    int? badge,
  }) {
    final c = Theme.of(context).colorScheme;
    final button = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: c.surfaceContainerHigh,
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 19, color: c.onSurface),
    );
    final child = onTap == null
        ? button
        : Material(
            type: MaterialType.transparency,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: button,
            ),
          );
    return Tooltip(
      message: tooltip,
      child: badge == null
          ? child
          : Badge(label: Text('$badge'), child: child),
    );
  }

  @override
  Widget build(BuildContext context) {
    final style = commerceStyle(ref);
    final c = Theme.of(context).colorScheme;
    final tree =
        ref.watch(commerceCategoryTreeProvider(_query.kind)).valueOrNull ?? [];
    final node = findShopNode(tree, _query.categoryId);
    final district = ref
        .watch(sessionControllerProvider)
        .valueOrNull
        ?.user
        .district;
    final effective =
        _query.district.isEmpty &&
            _query.lat == null &&
            !_query.everywhere &&
            _query.providerId == null &&
            _query.sort == 'featured'
        ? _query.copyWith(around: district ?? '', page: _query.page)
        : _query;
    final result = ref.watch(browseResultsProvider(effective));
    final title =
        node?['name']?.toString() ??
        switch (widget.collection) {
          'new' => 'New arrivals',
          'bestsellers' => 'Best sellers',
          _ =>
            widget.providerId != null
                ? 'Shop this seller'
                : widget.kind == 'service'
                ? 'Services'
                : 'The collection',
        };
    final collections = widget.providerId == null || widget.kind != 'product'
        ? const <dynamic>[]
        : ref
                  .watch(providerShopCategoriesProvider(widget.providerId!))
                  .valueOrNull ??
              [];
    final scopeFacets = widget.providerId == null
        ? null
        : ref
              .watch(
                browseFacetsProvider(
                  BrowseQuery(providerId: widget.providerId, kind: widget.kind),
                ),
              )
              .valueOrNull;
    final counts =
        scopeFacets?[collections.isNotEmpty
                ? 'shopCategoryCounts'
                : widget.kind == 'service'
                ? 'serviceCategoryCounts'
                : 'categoryCounts']
            as Map? ??
        const {};
    final storefrontCategories = _stockedCategories(
      collections.isNotEmpty ? collections : tree,
      counts,
    ).toList();
    final selectedCategory = collections.isNotEmpty
        ? _query.shopCategoryId
        : _query.categoryId;
    final filterCount =
        _query.activeCount +
        (selectedCategory == null ? 0 : 1) +
        (_query.district.isEmpty && _query.lat == null ? 0 : 1);
    final data = result.valueOrNull;
    final items = (data?['items'] as List? ?? [])
        .map((e) => Product.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    return Scaffold(
      appBar: CommerceAppBar(
        actions: [
          IconButton(
            tooltip: 'Share this collection',
            icon: const Icon(Icons.ios_share_outlined),
            onPressed: () async {
              final params = <String, dynamic>{
                if (_query.q.isNotEmpty) 'q': _query.q,
                if (_query.providerId != null)
                  'tab': _query.kind == 'service' ? 'services' : 'products',
                if (_query.providerId != null && _query.categoryId != null)
                  'cat': _query.categoryId,
                if (_query.providerId != null && _query.shopCategoryId != null)
                  'cat': _query.shopCategoryId,
                'sort': _query.sort,
                if (_query.min != null) 'min': '${_query.min}',
                if (_query.max != null) 'max': '${_query.max}',
                if (_query.discount) 'discount': '1',
                if (_query.district.isNotEmpty) 'district': _query.district,
                if (_query.lat != null) 'near': '1',
                if (_query.everywhere) 'loc': 'all',
                if (_query.country.isNotEmpty) 'country': _query.country,
                if (_query.culture.isNotEmpty) 'culture': _query.culture,
                for (final e in _query.attrs.entries) 'a.${e.key}': e.value,
              };
              final path = _query.providerId != null
                  ? '/provider/${_query.providerId}'
                  : _query.categoryId != null
                  ? '/shop/${_query.categoryId}'
                  : '/shop/all';
              await Clipboard.setData(
                ClipboardData(
                  text: Uri.https('gogabla.com', path, params).toString(),
                ),
              );
              if (context.mounted)
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Collection link copied')),
                );
            },
          ),
        ],
        title:
            widget.storefrontName ??
            (widget.providerId == null ? 'Gabla shop' : 'Seller collection'),
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(browseResultsProvider(effective));
          ref.invalidate(browseFacetsProvider(effective));
          await Future.wait([
            ref.read(browseResultsProvider(effective).future),
            if (widget.onStorefrontRefresh case final refresh?) refresh(),
          ]);
        },
        child: CustomScrollView(
          controller: _resultsScroll,
          key: PageStorageKey(
            'browse-${widget.categoryId}-${widget.providerId}-${widget.kind}',
          ),
          slivers: [
            if (widget.storefrontHeader case final Widget header)
              SliverToBoxAdapter(child: header),
            SliverToBoxAdapter(
              child: Padding(
                key: _controlsKey,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
                child: PageBand(
                  color: Color.lerp(c.surface, c.primary, .07)!,
                  elevation: 2,
                  borderRadius: BorderRadius.circular(commerceRadius(style)),
                  children: [
                    if (widget.storefrontTabs case final Widget tabs) ...[
                      tabs,
                      const SizedBox(height: 12),
                    ],
                    Text(
                      widget.providerId == null
                          ? title
                          : (widget.kind == 'service'
                                ? 'Browse services'
                                : 'Browse products'),
                      style: AppTypography.of(context).display(size: 26),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${data?['total'] ?? '…'} results${widget.providerId != null ? '' : ' · ${_query.lat != null
                                ? 'Within 15 km'
                                : _query.district.isNotEmpty
                                ? _query.district
                                : 'All Uganda'}'}',
                      style: TextStyle(color: c.onSurfaceVariant, fontSize: 12),
                    ),
                    if (storefrontCategories.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            ChoiceChip(
                              label: const Text('All categories'),
                              selected: selectedCategory == null,
                              onSelected: (_) =>
                                  _change(_query.copyWith(clearCategory: true)),
                            ),
                            for (final category in storefrontCategories)
                              Padding(
                                padding: const EdgeInsetsDirectional.only(
                                  start: 8,
                                ),
                                child: ChoiceChip(
                                  label: Text(
                                    '${category.name} · ${category.count}',
                                  ),
                                  selected: selectedCategory == category.id,
                                  onSelected: (_) => _change(
                                    _query
                                        .copyWith(clearCategory: true)
                                        .copyWith(
                                          categoryId: collections.isEmpty
                                              ? category.id
                                              : null,
                                          shopCategoryId: collections.isNotEmpty
                                              ? category.id
                                              : null,
                                        ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 16),
                    _BrowseSearchSize(
                      child: _searchOpen
                          ? Row(
                              key: const ValueKey('search-open'),
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _search,
                                    autofocus: _search.text.isEmpty,
                                    textInputAction: TextInputAction.search,
                                    decoration: InputDecoration(
                                      hintText: 'Search this collection',
                                      prefixIcon: const Icon(Icons.search),
                                      suffixIcon: IconButton(
                                        tooltip: 'Close search',
                                        icon: const Icon(Icons.close),
                                        onPressed: () {
                                          _search.clear();
                                          setState(() => _searchOpen = false);
                                          if (_query.q.isNotEmpty) {
                                            _change(_query.copyWith(q: ''));
                                          }
                                        },
                                      ),
                                    ),
                                    onSubmitted: (v) {
                                      _change(_query.copyWith(q: v));
                                      if (v.trim().isNotEmpty) {
                                        trackCommerce(ref, {
                                          'type': 'search',
                                          'query': v.trim(),
                                        });
                                      }
                                    },
                                  ),
                                ),
                              ],
                            )
                          : Row(
                              key: const ValueKey('search-closed'),
                              children: [
                                _iconAction(
                                  icon: Icons.search,
                                  tooltip: 'Search this collection',
                                  onTap: () =>
                                      setState(() => _searchOpen = true),
                                ),
                                const SizedBox(width: 10),
                                _iconAction(
                                  icon: Icons.tune,
                                  tooltip: 'Filters',
                                  onTap: _filters,
                                  badge: filterCount > 0 ? filterCount : null,
                                ),
                                const SizedBox(width: 10),
                                PopupMenuButton<String>(
                                  tooltip: 'Sort listings',
                                  initialValue: _query.sort,
                                  onSelected: (s) =>
                                      _change(_query.copyWith(sort: s)),
                                  itemBuilder: (_) => [
                                    for (final entry in shopSortLabels.entries)
                                      PopupMenuItem(
                                        value: entry.key,
                                        child: Text(entry.value),
                                      ),
                                  ],
                                  child: _iconAction(
                                    icon: Icons.swap_vert,
                                    tooltip: 'Sort: ${shopSortLabels[_query.sort] ?? 'Sort'}',
                                  ),
                                ),
                                const Spacer(),
                                SegmentedButton<bool>(
                                  showSelectedIcon: false,
                                  style: const ButtonStyle(
                                    visualDensity: VisualDensity.compact,
                                  ),
                                  segments: const [
                                    ButtonSegment(
                                      value: false,
                                      icon: Icon(Icons.grid_view, size: 18),
                                      tooltip: 'Grid view',
                                    ),
                                    ButtonSegment(
                                      value: true,
                                      icon: Icon(
                                        Icons.view_agenda_outlined,
                                        size: 18,
                                      ),
                                      tooltip: 'List view',
                                    ),
                                  ],
                                  selected: {_list},
                                  onSelectionChanged: (selection) async {
                                    final list = selection.single;
                                    setState(() => _list = list);
                                    final prefs =
                                        await SharedPreferences.getInstance();
                                    await prefs.setBool(
                                      'gabla_shop_list',
                                      list,
                                    );
                                  },
                                ),
                              ],
                            ),
                    ),
                    if (_query.activeCount > 0 ||
                        _query.q.isNotEmpty ||
                        _query.district.isNotEmpty ||
                        _query.lat != null)
                      Wrap(
                        spacing: 6,
                        runSpacing: 2,
                        children: [
                          if (_query.q.isNotEmpty)
                            InputChip(
                              label: Text('“${_query.q}”'),
                              onDeleted: () {
                                _search.clear();
                                _change(_query.copyWith(q: ''));
                              },
                            ),
                          if (_query.min != null || _query.max != null)
                            InputChip(
                              label: Text(
                                'UGX ${_query.min?.round() ?? 0} – ${_query.max?.round() ?? 'any'}',
                              ),
                              onDeleted: () =>
                                  _change(_query.copyWith(clearPrice: true)),
                            ),
                          if (_query.discount)
                            InputChip(
                              label: const Text('On sale'),
                              onDeleted: () =>
                                  _change(_query.copyWith(discount: false)),
                            ),
                          if (_query.district.isNotEmpty || _query.lat != null)
                            InputChip(
                              label: Text(
                                _query.lat != null
                                    ? 'Near me'
                                    : _query.district,
                              ),
                              onDeleted: () => _change(
                                _query.copyWith(
                                  clearLocation: true,
                                  everywhere: true,
                                ),
                              ),
                            ),
                          if (_query.country.isNotEmpty)
                            InputChip(
                              label: const Text('Country selected'),
                              onDeleted: () =>
                                  _change(_query.copyWith(country: '')),
                            ),
                          if (_query.culture.isNotEmpty)
                            InputChip(
                              label: const Text('Culture selected'),
                              onDeleted: () =>
                                  _change(_query.copyWith(culture: '')),
                            ),
                          for (final entry in _query.attrs.entries)
                            for (final value in entry.value)
                              InputChip(
                                label: Text(value),
                                onDeleted: () {
                                  final attrs = {..._query.attrs};
                                  attrs[entry.key] = entry.value
                                      .where((v) => v != value)
                                      .toList();
                                  attrs.removeWhere((k, v) => v.isEmpty);
                                  _change(_query.copyWith(attrs: attrs));
                                },
                              ),
                        ],
                      ),
                    if (data?['widened'] == true)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'We widened your search to find more matches.',
                        ),
                      ),
                    if (_notice != null) Text(_notice!),
                    if (data?['arrangedAround'] != null)
                      Text('Arranged around ${data!['arrangedAround']}'),
                    if (widget.providerId == null &&
                        district != null &&
                        _query.district.isEmpty &&
                        !_query.everywhere)
                      TextButton.icon(
                        icon: const Icon(Icons.location_on_outlined, size: 16),
                        onPressed: () =>
                            _change(_query.copyWith(district: district)),
                        label: Text('Search around $district'),
                      ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverToBoxAdapter(
                child: result.when(
                  loading: () => const CommerceLoading(),
                  error: (e, _) => CommerceEmpty(
                    title: 'Couldn’t load these finds',
                    message: friendlyErrorMessage(e),
                    action: 'Try again',
                    onAction: () =>
                        ref.invalidate(browseResultsProvider(effective)),
                  ),
                  data: (_) => items.isEmpty
                      ? CommerceEmpty(
                          title: 'A little further afield?',
                          message:
                              'Try a broader search or adjust your filters.',
                          action: 'Reset filters',
                          onAction: () => _change(
                            BrowseQuery(
                              categoryId: widget.categoryId,
                              providerId: widget.providerId,
                              collection: widget.collection,
                              kind: widget.kind,
                            ),
                          ),
                        )
                      : AnimatedSwitcher(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 300),
                          child: ProductLayout(
                            key: ValueKey(
                              '$_list-${_query.page}-${_query.sort}',
                            ),
                            items: items,
                            listView: _list,
                          ),
                        ),
                ),
              ),
            ),
            if (data != null && (data['total'] as num? ?? 0) > 24)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      OutlinedButton(
                        onPressed: _query.page > 1
                            ? () => _change(
                                _query.copyWith(page: _query.page - 1),
                              )
                            : null,
                        child: const Text('Previous'),
                      ),
                      Text(
                        '${_query.page} / ${((data['total'] as num) / 24).ceil()}',
                      ),
                      FilledButton(
                        onPressed: _query.page * 24 < (data['total'] as num)
                            ? () => _change(
                                _query.copyWith(page: _query.page + 1),
                              )
                            : null,
                        child: const Text('Next'),
                      ),
                    ],
                  ),
                ),
              ),
            if (widget.storefrontFooter case final Widget footer)
              SliverToBoxAdapter(child: footer),
            const SliverToBoxAdapter(child: SizedBox(height: 32)),
          ],
        ),
      ),
    );
  }
}

int _categoryCount(Map node, Map counts) =>
    (counts[node['id']] as num? ?? 0).toInt() +
    (node['children'] as List? ?? []).whereType<Map>().fold(
      0,
      (sum, child) => sum + _categoryCount(child, counts),
    );

Iterable<({String id, String name, int count})> _stockedCategories(
  List<dynamic> tree,
  Map counts,
) sync* {
  for (final node in tree.whereType<Map>()) {
    final count = _categoryCount(node, counts);
    if (count <= 0 || node['id'] == null) continue;
    yield (
      id: node['id'].toString(),
      name: node['name']?.toString() ?? 'Category',
      count: count,
    );
  }
}

class ShopFilterSheet extends ConsumerStatefulWidget {
  const ShopFilterSheet({super.key, required this.query});
  final BrowseQuery query;
  @override
  ConsumerState<ShopFilterSheet> createState() => _ShopFilterSheetState();
}

class _ShopFilterSheetState extends ConsumerState<ShopFilterSheet> {
  late BrowseQuery _draft = widget.query;
  late final _min = TextEditingController(
    text: _draft.min?.toStringAsFixed(0) ?? '',
  );
  late final _max = TextEditingController(
    text: _draft.max?.toStringAsFixed(0) ?? '',
  );
  final _district = TextEditingController();
  String? _notice;
  bool _locating = false;
  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    _district.dispose();
    super.dispose();
  }

  void _update(BrowseQuery q) => setState(() => _draft = q);
  Future<void> _near() async {
    setState(() => _locating = true);
    try {
      final p = await ref.read(deviceLocationServiceProvider).currentLocation();
      if (!mounted) return;
      _update(
        _draft.copyWith(clearLocation: true).copyWith(lat: p.lat, lng: p.lng),
      );
    } catch (_) {
      if (mounted)
        setState(
          () => _notice =
              'Location unavailable. Choose a district or search all Uganda.',
        );
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final facets = ref.watch(browseFacetsProvider(_draft)).valueOrNull ?? {};
    final tree =
        ref.watch(commerceCategoryTreeProvider(_draft.kind)).valueOrNull ?? [];
    final node = findShopNode(tree, _draft.categoryId);
    final defs = (node?['effectiveListingFields'] as List? ?? []);
    final attrs = Map<String, dynamic>.from(facets['attributes'] as Map? ?? {});
    final audience = ref.watch(audienceCatalogProvider).valueOrNull ?? {};
    final shopCats = _draft.providerId != null && _draft.kind == 'product'
        ? ref
                  .watch(providerShopCategoriesProvider(_draft.providerId!))
                  .valueOrNull ??
              []
        : <dynamic>[];
    final categoryFacets =
        (_draft.providerId != null &&
            (_draft.categoryId != null || _draft.shopCategoryId != null))
        ? ref
                  .watch(
                    browseFacetsProvider(_draft.copyWith(clearCategory: true)),
                  )
                  .valueOrNull ??
              facets
        : facets;
    final counts = Map<String, dynamic>.from(
      categoryFacets[shopCats.isNotEmpty
                  ? 'shopCategoryCounts'
                  : _draft.kind == 'service'
                  ? 'serviceCategoryCounts'
                  : 'categoryCounts']
              as Map? ??
          {},
    );
    Widget heading(String t) => Padding(
      padding: const EdgeInsets.only(top: 20, bottom: 12),
      child: Text(t, style: Theme.of(context).textTheme.titleMedium),
    );
    List<Widget> categories(List<dynamic> nodes, [int depth = 0]) => [
      for (final raw in nodes.whereType<Map>())
        if (_draft.providerId == null || _categoryCount(raw, counts) > 0) ...[
          Padding(
            padding: EdgeInsets.only(left: depth * 14.0),
            child: RadioListTile<String>(
              dense: true,
              contentPadding: EdgeInsets.zero,
              value: raw['id'].toString(),
              groupValue: shopCats.isEmpty
                  ? _draft.categoryId
                  : _draft.shopCategoryId,
              title: Text(raw['name']?.toString() ?? 'Category'),
              secondary: Text(
                '${_categoryCount(raw, counts)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              onChanged: (id) => _update(
                _draft
                    .copyWith(clearCategory: true)
                    .copyWith(
                      categoryId: shopCats.isEmpty ? id : null,
                      shopCategoryId: shopCats.isNotEmpty ? id : null,
                    ),
              ),
            ),
          ),
          ...categories(raw['children'] as List? ?? [], depth + 1),
        ],
    ];
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Filters',
                  style: AppTypography.of(context).display(size: 29),
                ),
              ),
              TextButton(
                onPressed: () {
                  _min.clear();
                  _max.clear();
                  _update(
                    BrowseQuery(
                      categoryId: widget.query.providerId == null
                          ? widget.query.categoryId
                          : null,
                      providerId: widget.query.providerId,
                      kind: widget.query.kind,
                      collection: widget.query.collection,
                    ),
                  );
                },
                child: const Text('Reset'),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 30),
            children: [
              heading('Location'),
              Wrap(
                spacing: 8,
                children: [
                  ActionChip(
                    avatar: const Icon(Icons.near_me_outlined, size: 16),
                    label: Text(_locating ? 'Locating…' : 'Near me · 15 km'),
                    onPressed: _locating ? null : _near,
                  ),
                  ActionChip(
                    label: const Text('All Uganda'),
                    onPressed: () => _update(
                      _draft.copyWith(clearLocation: true, everywhere: true),
                    ),
                  ),
                ],
              ),
              if (_notice != null) Text(_notice!),
              if (_draft.district.isNotEmpty || _draft.lat != null)
                Text(
                  _draft.lat != null
                      ? 'Using your current position'
                      : _draft.district,
                ),
              Autocomplete<String>(
                optionsBuilder: (v) =>
                    ((facets['districts'] as List? ?? []).map(
                      (d) => d['name'].toString(),
                    )).where(
                      (d) => d.toLowerCase().contains(v.text.toLowerCase()),
                    ),
                onSelected: (v) => _update(
                  _draft.copyWith(clearLocation: true).copyWith(district: v),
                ),
                fieldViewBuilder: (context, controller, focus, submit) =>
                    TextField(
                      controller: controller,
                      focusNode: focus,
                      decoration: const InputDecoration(
                        labelText: 'Choose a district',
                      ),
                      onSubmitted: (v) {
                        if ((facets['districts'] as List? ?? []).any(
                          (d) => d['name'] == v,
                        ))
                          _update(
                            _draft
                                .copyWith(clearLocation: true)
                                .copyWith(district: v),
                          );
                      },
                    ),
              ),
              heading('Price range · UGX'),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _min,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Minimum'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: _max,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Maximum'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  for (final b
                      in (facets['price'] as Map? ?? {})['buckets'] as List? ??
                          [])
                    ActionChip(
                      label: Text(
                        '${b['min'] ?? 0} – ${b['max'] ?? 'any'} · ${b['count']}',
                      ),
                      onPressed: () {
                        _min.text = b['min']?.toString() ?? '';
                        _max.text = b['max'] == null
                            ? ''
                            : ((b['max'] as num) - 1).toString();
                        _update(
                          _draft
                              .copyWith(clearPrice: true)
                              .copyWith(
                                min: double.tryParse(_min.text),
                                max: double.tryParse(_max.text),
                              ),
                        );
                      },
                    ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Only discounted finds'),
                subtitle: Text('${facets['discountCount'] ?? 0} available'),
                value: _draft.discount,
                onChanged: (v) => _update(_draft.copyWith(discount: v)),
              ),
              for (final kind in ['countries', 'cultures'])
                if ((audience[kind] as List? ?? []).isNotEmpty) ...[
                  heading(
                    kind == 'countries' ? 'Country served' : 'Culture served',
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final a in audience[kind] as List)
                        FilterChip(
                          label: Text(a['name'].toString()),
                          selected:
                              (kind == 'countries'
                                  ? _draft.country
                                  : _draft.culture) ==
                              a['id'],
                          onSelected: (v) => _update(
                            kind == 'countries'
                                ? _draft.copyWith(country: v ? a['id'] : '')
                                : _draft.copyWith(culture: v ? a['id'] : ''),
                          ),
                        ),
                    ],
                  ),
                ],
              for (final entry in attrs.entries) ...[
                heading(
                  defs
                          .cast<Map>()
                          .where((f) => f['key'] == entry.key)
                          .firstOrNull?['label']
                          ?.toString() ??
                      entry.key.replaceAllMapped(
                        RegExp(r'[A-Z]'),
                        (m) => ' ${m[0]}',
                      ),
                ),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final option in entry.value as List)
                      FilterChip(
                        label: Text('${option['value']} · ${option['count']}'),
                        selected:
                            _draft.attrs[entry.key]?.contains(
                              option['value'].toString(),
                            ) ??
                            false,
                        onSelected: (selected) {
                          final next = {..._draft.attrs};
                          final values = [...?next[entry.key]];
                          if (selected) {
                            values.add(option['value'].toString());
                          } else {
                            values.remove(option['value'].toString());
                          }
                          if (values.isEmpty) {
                            next.remove(entry.key);
                          } else {
                            next[entry.key] = values;
                          }
                          _update(_draft.copyWith(attrs: next));
                        },
                      ),
                  ],
                ),
              ],
              heading('Categories'),
              TextButton(
                onPressed: () => _update(_draft.copyWith(clearCategory: true)),
                child: const Text('All categories'),
              ),
              ...categories(shopCats.isNotEmpty ? shopCats : tree),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              12 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  final min = double.tryParse(_min.text),
                      max = double.tryParse(_max.text);
                  if ((min != null && min < 0) ||
                      (max != null && max < 0) ||
                      (min != null && max != null && min > max)) {
                    setState(() => _notice = 'Enter a valid price range.');
                    return;
                  }
                  Navigator.pop(
                    context,
                    _draft
                        .copyWith(clearPrice: true)
                        .copyWith(min: min, max: max),
                  );
                },
                child: Text(
                  'Show matching finds${facets['total'] != null ? ' · ${facets['total']}' : ''}',
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}


class _BrowseSearchSize extends StatelessWidget {
  const _BrowseSearchSize({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: child,
    );
  }
}
