import 'package:flutter/material.dart';
import 'package:viam_sdk/protos/app/app.dart';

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

  @override
  void initState() {
    super.initState();
    _initState();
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
              : ListView.builder(
                itemCount: parentLocations.length,
                itemBuilder: (_, index) {
                  final location = parentLocations[index];
                  return ListTile(
                    title: Text(location.name),
                    onTap: () => _navigateToLocation(location),
                    trailing: const Icon(Icons.chevron_right),
                  );
                },
              ),
    );
  }
}
