import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../../core/widgets/directory_widgets.dart';
import '../../education/education_browse.dart';
import '../../education/education_data.dart';
import '../../guest_houses/domain/guest_house.dart';
import '../../professionals/professional_data.dart';
import '../../venues/venue_data.dart';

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
  experts('Local experts'),
  events('Events'),
  learning('Learning');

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
  _Group.events: [
    (
      name: 'Venues',
      subtitle: 'Find event spaces and packages',
      artwork: 'services_venues',
      fallback: Icons.celebration_outlined,
      route: venueRoot,
      keywords: 'event function hall wedding reception conference parties hire',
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
  _Group.learning: [
    (
      name: 'Education',
      subtitle: 'Find schools, institutions and courses',
      artwork: '',
      fallback: Icons.school_rounded,
      route: educationRoot,
      keywords: 'study college university training campus education',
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
                  color: directoryInk,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            for (final group in <_Group?>[null, ..._Group.values])
              ListTile(
                title: Text(
                  group?.title ?? 'All services',
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    color: directoryInk,
                  ),
                ),
                selected: group == _filter,
                selectedTileColor: directoryPanel,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                trailing: group == _filter
                    ? const Icon(Icons.check_rounded, color: directoryInk)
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
        systemNavigationBarColor: directoryCanvas,
        systemNavigationBarIconBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: directoryCanvas,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                child: DirectorySearch(
                  hint: 'Search services',
                  controller: _search,
                  onChanged: _updateQuery,
                  trailing: _ServiceFilterButton(
                    filtering: _filter != null,
                    onFilter: _showFilters,
                  ),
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
                                color: directoryInk,
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 6),
                            const Text(
                              'Try another search or clear the filters.',
                              style: TextStyle(
                                fontFamily: 'Inter',
                                color: directoryMuted,
                              ),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: directoryInk,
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
                        child: DirectorySection(
                          title: key.title,
                          rows: [
                            for (final entry in value)
                              DirectoryRow(
                                title: entry.name,
                                subtitle: entry.subtitle,
                                leading: entry.route == educationRoot
                                    ? const EducationIcon()
                                    : Image.asset(
                                        'assets/artwork/${entry.artwork}.webp',
                                        excludeFromSemantics: true,
                                        errorBuilder: (_, _, _) => Icon(
                                          entry.fallback,
                                          color: directoryInk,
                                        ),
                                      ),
                                onTap: () => context.push(entry.route),
                              ),
                          ],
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

class _ServiceFilterButton extends StatelessWidget {
  const _ServiceFilterButton({required this.filtering, required this.onFilter});

  final bool filtering;
  final VoidCallback onFilter;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 5),
    child: IconButton(
      tooltip: filtering ? 'Filters applied' : 'Filter services',
      onPressed: onFilter,
      style: IconButton.styleFrom(
        foregroundColor: filtering ? directoryInk : Colors.white,
        padding: EdgeInsets.zero,
      ),
      icon: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: filtering ? directoryControl : directoryInk,
          borderRadius: BorderRadius.circular(10),
        ),
        alignment: Alignment.center,
        child: Icon(
          Icons.sort_rounded,
          size: 20,
          color: filtering ? directoryInk : Colors.white,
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
      color: directoryCanvas,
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
                      color: directoryInk,
                      icon: item.path == '/services'
                          ? Container(
                              padding: const EdgeInsets.all(6),
                              decoration: BoxDecoration(
                                color: directoryInk,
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
