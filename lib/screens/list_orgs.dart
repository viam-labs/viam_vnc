import 'package:flutter/material.dart';
import 'package:viam_sdk/protos/app/app.dart';

import '../filter.dart';
import '../session.dart';
import 'list_locations.dart';
import 'settings.dart';

class ListOrgsScreen extends StatefulWidget {
  final ViamSession _session;

  const ListOrgsScreen(this._session, {super.key});

  @override
  State<StatefulWidget> createState() => _ListOrgsState();
}

class _ListOrgsState extends State<ListOrgsScreen> {
  bool _isLoading = true;
  Object? _error;
  List<Organization> organizations = [];
  bool _showSettings = false;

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
      final orgs = await widget._session.run(
        (viam) => viam.appClient.listOrganizations(),
      );
      orgs.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      setState(() {
        organizations = orgs;
        _isLoading = false;
      });
      if (orgs.length == 1) {
        return _navigateToOrg(orgs.first);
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

  void _navigateToOrg(Organization org) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ListLocationsScreen(widget._session, org),
      ),
    );
  }

  Future<void> showSettings(BuildContext context) async {
    return showDialog(
      context: context,
      builder: (context) {
        return SimpleDialog(children: [SettingsScreen()]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text("Organizations"),
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              showSettings(context);
              // setState(() {
              //   _showSettings = !_showSettings;
              // });
            },
          ),
        ],
      ),
      body: Stack(
        children: [
          _isLoading
              ? const Center(child: CircularProgressIndicator.adaptive())
              : _error != null
              ? LoadError(_error!, onRetry: _initState)
              : FilteredList(
                controller: _filter,
                hint: 'Filter organizations',
                items: [
                  for (final org in organizations)
                    if (matchesFilter(org.name, _filter.text))
                      FilterItem(
                        org.name,
                        hasChildren: true,
                        onTap: () => _navigateToOrg(org),
                      ),
                ],
              ),
          if (_showSettings)
            Center(
              child: Container(
                width: 600,
                height: 400,
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withAlpha(20),
                      blurRadius: 8,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: SettingsScreen(),
              ),
            ),
        ],
      ),
    );
  }
}
