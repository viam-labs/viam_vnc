import 'package:flutter/material.dart';
import 'package:viam_sdk/protos/app/app.dart';

import '../filter.dart';
import '../session.dart';
import 'location.dart';

class ListLocationsScreen extends StatefulWidget {
  final ViamSession _session;
  final Organization org;

  const ListLocationsScreen(this._session, this.org, {super.key});

  @override
  State<StatefulWidget> createState() => _ListLocationsState();
}

class _ListLocationsState extends State<ListLocationsScreen> {
  bool _isLoading = true;
  Object? _error;

  List<Location> locations = [];
  List<Location> parentLocations = [];

  final _filter = TextEditingController();

  @override
  void initState() {
    super.initState();
    _filter.addListener(() => setState(() {}));
    _initState();
  }

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  Future<void> _initState() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final locations = await widget._session.run(
        (viam) => viam.appClient.listLocations(widget.org.id),
      );
      locations.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      setState(() {
        this.locations = locations;
        // A location is top-level if it has no parent, or if its parent is
        // not visible to this user (e.g. access granted only to a nested
        // location).
        final ids = locations.map((loc) => loc.id).toSet();
        parentLocations =
            locations
                .where(
                  (loc) =>
                      loc.parentLocationId.isEmpty ||
                      !ids.contains(loc.parentLocationId),
                )
                .toList();
        _isLoading = false;
      });
      if (locations.length == 1) {
        return _navigateToLocation(locations.first);
      }
    } on SessionExpiredException {
      if (mounted) await showSessionExpired(context);
    } catch (err) {
      setState(() {
        _error = err;
        _isLoading = false;
      });
    }
  }

  /// The names of [location]'s ancestors, outermost first, joined by ›.
  /// Null for a top-level location.
  String? _parentPath(Location location) {
    final byId = {for (final loc in locations) loc.id: loc};
    final names = <String>[];
    var parent = byId[location.parentLocationId];
    while (parent != null && names.length < locations.length) {
      names.insert(0, parent.name);
      parent = byId[parent.parentLocationId];
    }
    return names.isEmpty ? null : names.join(' › ');
  }

  /// With no filter, the top-level locations. With a filter, every matching
  /// location at any depth, with its parents shown underneath.
  List<FilterItem> _items() {
    final query = _filter.text.trim();
    final shown =
        query.isEmpty
            ? parentLocations
            : locations.where((loc) => matchesFilter(loc.name, query));
    return [
      for (final loc in shown)
        FilterItem(
          loc.name,
          subtitle: query.isEmpty ? null : _parentPath(loc),
          hasChildren: true,
          onTap: () => _navigateToLocation(loc),
        ),
    ];
  }

  void _navigateToLocation(Location location) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => LocationScreen(widget._session, location, locations),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          children: [
            const Text('Locations'),
            Text(widget.org.name, style: TextStyle(fontSize: 12)),
          ],
        ),
      ),
      body:
          _isLoading
              ? const Center(child: CircularProgressIndicator.adaptive())
              : _error != null
              ? LoadError(_error!, onRetry: _initState)
              : FilteredList(
                controller: _filter,
                hint: 'Filter locations, including nested ones',
                items: _items(),
              ),
    );
  }
}
