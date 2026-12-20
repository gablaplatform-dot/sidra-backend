import 'dart:async';
import 'package:flutter/material.dart';

import '../theme.dart';
import '../services/api_client.dart';

/// Opens a search-and-pick sheet for the admin-maintained vehicle model catalog.
/// Returns the chosen name, a typed-in name that isn't in the catalog yet (the
/// backend adds it automatically when the driver submits), or null if cancelled.
Future<String?> pickVehicleModel(BuildContext context, ApiClient api, {String? initial}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (ctx) => _VehicleModelPickerSheet(api: api, initial: initial),
  );
}

class _VehicleModelPickerSheet extends StatefulWidget {
  final ApiClient api;
  final String? initial;
  const _VehicleModelPickerSheet({required this.api, this.initial});

  @override
  State<_VehicleModelPickerSheet> createState() => _VehicleModelPickerSheetState();
}

class _VehicleModelPickerSheetState extends State<_VehicleModelPickerSheet> {
  late final _searchCtrl = TextEditingController(text: widget.initial ?? '');
  Timer? _debounce;
  List<String> _results = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search(_searchCtrl.text);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), () => _search(value));
    setState(() {});
  }

  Future<void> _search(String query) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = query.trim();
      final result = await widget.api.request(
        '/rides/vehicle-models${q.isEmpty ? '' : '?q=${Uri.encodeQueryComponent(q)}'}',
      ) as Map<String, dynamic>;
      final items = (result['items'] as List? ?? [])
          .map((e) => (e as Map<String, dynamic>)['name'] as String)
          .toList();
      if (mounted) setState(() => _results = items);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim();
    final hasExactMatch = _results.any((r) => r.toLowerCase() == query.toLowerCase());
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 44,
              height: 4,
              margin: const EdgeInsets.symmetric(vertical: 12),
              decoration: BoxDecoration(color: GablaColors.border, borderRadius: BorderRadius.circular(3)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text('Vehicle model', style: TextStyle(fontWeight: FontWeight.w800, color: GablaColors.navy, fontSize: 16)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
              child: TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: _onChanged,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Search e.g. Toyota Corolla',
                ),
              ),
            ),
            Flexible(
              child: _loading
                  ? const Padding(
                      padding: EdgeInsets.symmetric(vertical: 24),
                      child: Center(child: CircularProgressIndicator(strokeWidth: 2.4)),
                    )
                  : ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.only(bottom: 12),
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                            child: Text(_error!, style: const TextStyle(color: GablaColors.danger)),
                          ),
                        for (final name in _results)
                          ListTile(
                            leading: const Icon(Icons.directions_car_filled_outlined, color: GablaColors.navy),
                            title: Text(name),
                            onTap: () => Navigator.pop(context, name),
                          ),
                        if (_results.isEmpty && !_loading && _error == null)
                          const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                            child: Text("No matches yet - add yours below.", style: TextStyle(color: GablaColors.textMuted)),
                          ),
                        if (query.isNotEmpty && !hasExactMatch)
                          ListTile(
                            leading: const Icon(Icons.add_circle_outline, color: GablaColors.tealDark),
                            title: Text('Add "$query"'),
                            subtitle: const Text("Not listed? Use this and we'll add it."),
                            onTap: () => Navigator.pop(context, query),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
