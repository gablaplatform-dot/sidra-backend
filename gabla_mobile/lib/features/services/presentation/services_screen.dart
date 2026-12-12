import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../guest_houses/domain/guest_house.dart';
import '../../professionals/professional_data.dart';

const _canvas = Color(0xFFF5F5F5);
const _panel = Color(0xFFECECEC);
const _control = Color(0xFFE1E1E1);
const _ink = Color(0xFF161616);
const _muted = Color(0xFF646464);

typedef _ServiceEntry = ({
  String name,
  String subtitle,
  String artwork,
  IconData fallback,
  String route,
  String keywords,
});

enum _Group {
  stays('Stays & rentals'),
  experts('Local experts');

  const _Group(this.title);
  final String title;
}

const _services = <_Group, List<_ServiceEntry>>{
  _Group.stays: [
    (
      name: 'Renting',
      subtitle: 'Find a home or list your property',
      artwork: 'services_renting',
      fallback: Icons.house_rounded,
      route: '/services/renting',
      keywords: 'housing apartment house home month long term landlord rent',
    ),
    (
      name: 'Guest Houses',
      subtitle: 'Find a room for a short stay',
      artwork: 'services_guest_houses',
      fallback: Icons.bed_rounded,
      route: stayRoot,
      keywords:
          'hotel accommodation airbnb air bnb lodging holiday room guesthouse',
    ),
  ],
  _Group.experts: [
    (
      name: 'Professionals',
      subtitle: 'Find specialists and their services',
      artwork: 'services_professionals',
      fallback: Icons.badge_rounded,
      route: professionalRoot,
      keywords:
          'doctor lawyer architect photographer dentist electrician expert',
    ),
  ],
};

class ServicesScreen extends StatefulWidget {
  const ServicesScreen({super.key});

  @override
  State<ServicesScreen> createState() => _ServicesScreenState();
}

class _ServicesScreenState extends State<ServicesScreen> {
  final _search = TextEditingController();
  final _collapsed = <_Group>{};
  _Group? _filter;
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _updateQuery(String text) {
    setState(() {
      _query = text.trim().toLowerCase();
      _collapsed.clear();
    });
  }

  Future<void> _showFilters() async {
    FocusScope.of(context).unfocus();
    final choice = await showModalBottomSheet<({_Group? group})>(
      context: context,
      backgroundColor: Colors.white,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                'Filter services',
                style: TextStyle(
                  fontFamily: 'Inter',
                  color: _ink,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final group in <_Group?>[null, ..._Group.values])
              ListTile(
                title: Text(
                  group?.title ?? 'All services',
                  style: const TextStyle(fontFamily: 'Inter', color: _ink),
                ),
                selected: group == _filter,
                selectedTileColor: _panel,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                trailing: group == _filter
                    ? const Icon(Icons.check_rounded, color: _ink)
                    : null,
                onTap: () => Navigator.pop(context, (group: group)),
              ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    setState(() {
      _filter = choice.group;
      _collapsed.clear();
    });
  }

  Map<_Group, List<_ServiceEntry>> get _matches {
    final words = _query.split(RegExp(r'\s+')).where((word) => word.isNotEmpty);
    final groups = <_Group, List<_ServiceEntry>>{};
    for (final MapEntry(:key, :value) in _services.entries) {
      if (_filter != null && key != _filter) continue;
      final filtered = value.where((entry) {
        final index =
            '${key.title} ${entry.name} ${entry.subtitle} ${entry.keywords}'
                .toLowerCase();
        return words.every(index.contains);
      }).toList();
      if (filtered.isNotEmpty) groups[key] = filtered;
    }
    return groups;
  }

  @override
  Widget build(BuildContext context) {
    final matches = _matches;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        systemNavigationBarColor: _canvas,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: _canvas,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: _ServicesSearch(
                  controller: _search,
                  filtering: _filter != null,
                  onChanged: _updateQuery,
                  onFilter: _showFilters,
                  onClear: () {
                    _search.clear();
                    _updateQuery('');
                  },
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  children: [
                    if (matches.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'No matching services',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                color: _ink,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Try another search or clear the filters.',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                color: _muted,
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: _ink,
                              ),
                              onPressed: () {
                                _search.clear();
                                setState(() {
                                  _query = '';
                                  _filter = null;
                                  _collapsed.clear();
                                });
                              },
                              child: const Text('Show all services'),
                            ),
                          ],
                        ),
                      ),
                    for (final MapEntry(:key, :value) in matches.entries)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 14),
                        child: _ServiceSection(
                          title: key.title,
                          entries: value,
                          expanded: !_collapsed.contains(key),
                          animationDuration: duration,
                          onToggle: () => setState(() {
                            if (!_collapsed.remove(key)) _collapsed.add(key);
                          }),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        bottomNavigationBar: const _ServicesDock(),
      ),
    );
  }
}

class _ServicesSearch extends StatelessWidget {
  const _ServicesSearch({
    required this.controller,
    required this.filtering,
    required this.onChanged,
    required this.onFilter,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool filtering;
  final ValueChanged<String> onChanged;
  final VoidCallback onFilter, onClear;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: controller,
              onChanged: onChanged,
              cursorColor: _ink,
              textInputAction: TextInputAction.search,
              style: const TextStyle(
                fontFamily: 'Inter',
                color: _ink,
                fontSize: 15,
              ),
              decoration: const InputDecoration(
                hintText: 'Search services',
                hintStyle: TextStyle(fontFamily: 'Inter', color: _muted),
                prefixIcon: Icon(Icons.search_rounded, color: _ink, size: 21),
                prefixIconConstraints: BoxConstraints(minWidth: 46),
                contentPadding: EdgeInsets.symmetric(vertical: 14),
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
              ),
            ),
          ),
          if (controller.text.isNotEmpty)
            IconButton(
              tooltip: 'Clear search',
              onPressed: onClear,
              icon: const Icon(Icons.close, color: _muted, size: 19),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            child: IconButton(
              tooltip: filtering ? 'Filters applied' : 'Filter services',
              onPressed: onFilter,
              style: IconButton.styleFrom(
                foregroundColor: filtering ? _ink : Colors.white,
                padding: EdgeInsets.zero,
              ),
              icon: Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: filtering ? _control : _ink,
                  borderRadius: BorderRadius.circular(10),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.sort_rounded,
                  size: 20,
                  color: filtering ? _ink : Colors.white,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ServiceSection extends StatelessWidget {
  const _ServiceSection({
    required this.title,
    required this.entries,
    required this.expanded,
    required this.onToggle,
    required this.animationDuration,
  });

  final String title;
  final List<_ServiceEntry> entries;
  final bool expanded;
  final VoidCallback onToggle;
  final Duration animationDuration;

  @override
  Widget build(BuildContext context) => Material(
    color: _panel,
    shape: RoundedRectangleBorder(
      side: const BorderSide(color: Color(0xFFE5E5E5)),
      borderRadius: BorderRadius.circular(22),
    ),
    clipBehavior: Clip.antiAlias,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              onTap: onToggle,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(4, 8, 2, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontFamily: 'Inter',
                          color: _ink,
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.9,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: _control,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Icon(
                        expanded
                            ? Icons.keyboard_arrow_up_rounded
                            : Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: _muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          AnimatedSize(
            duration: animationDuration,
            alignment: Alignment.topCenter,
            curve: Curves.easeOutCubic,
            child: expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final item in entries)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: _ServiceRow(entry: item),
                        ),
                    ],
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    ),
  );
}

class _ServiceRow extends StatelessWidget {
  const _ServiceRow({required this.entry});

  final _ServiceEntry entry;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(15),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => context.push(entry.route),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 10, 12, 10),
        child: Row(
          children: [
            Image.asset(
              'assets/artwork/${entry.artwork}.webp',
              width: 44,
              height: 44,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => SizedBox.square(
                dimension: 44,
                child: Icon(entry.fallback, color: _ink),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.name,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      color: _ink,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    entry.subtitle,
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      color: _muted,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            const Icon(Icons.chevron_right_rounded, color: _muted, size: 18),
          ],
        ),
      ),
    ),
  );
}

class _ServicesDock extends StatelessWidget {
  const _ServicesDock();

  @override
  Widget build(BuildContext context) {
    final items = [
      (label: 'Home', icon: Icons.home_outlined, path: '/home'),
      (label: 'Services', icon: Icons.grid_view_rounded, path: '/services'),
      (
        label: 'Bookings',
        icon: Icons.access_time_rounded,
        path: '$stayRoot/bookings',
      ),
      (label: 'Account', icon: Icons.account_circle_outlined, path: '/profile'),
    ];
    return Material(
      color: _canvas,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          child: Row(
            children: [
              for (final item in items)
                Expanded(
                  child: Semantics(
                    selected: item.path == '/services',
                    child: IconButton(
                      tooltip: item.label,
                      onPressed: () {
                        if (item.path == '/services') return;
                        if (item.path == '/home') {
                          context.go(item.path);
                        } else {
                          context.push(item.path);
                        }
                      },
                      color: _ink,
                      icon: item.path == '/services'
                          ? Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: _ink,
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                item.icon,
                                size: 17,
                                color: Colors.white,
                              ),
                            )
                          : Icon(item.icon, size: 23),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
