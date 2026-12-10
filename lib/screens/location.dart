import 'package:flutter/material.dart';
import 'package:viam_sdk/protos/app/app.dart';

import '../session.dart';
import 'robot.dart';

class LocationScreen extends StatefulWidget {
  final ViamSession _session;
  final Location location;
  final List<Location> allLocations;

  const LocationScreen(
    this._session,
    this.location,
    this.allLocations, {
    super.key,
  });

  @override
  State<StatefulWidget> createState() => _LocationState();
}

class _LocationState extends State<LocationScreen> {
  bool _isLoading = true;
  Object? _error;
  List<Robot> robots = [];

  List<Location> get _children =>
      widget.allLocations
          .where((loc) => loc.parentLocationId == widget.location.id)
          .toList();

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
      final robots = await widget._session.run(
        (viam) => viam.appClient.listRobots(widget.location.id),
      );
      robots.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      setState(() {
        this.robots = robots;
        _isLoading = false;
      });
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
        builder:
            (_) =>
                LocationScreen(widget._session, location, widget.allLocations),
      ),
    );
  }

  void _navigateToRobot(Robot robot) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => RobotScreen(widget._session, robot)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final children = _children;
    return Scaffold(
      appBar: AppBar(title: Text(widget.location.name)),
      body:
          _isLoading
              ? const Center(child: CircularProgressIndicator.adaptive())
              : _error != null
              ? LoadError(_error!, onRetry: _initState)
              : ListView.builder(
                itemCount: children.length + robots.length,
                itemBuilder: (_, index) {
                  if (index < children.length) {
                    final location = children[index];
                    return ListTile(
                      title: Text(location.name),
                      onTap: () => _navigateToLocation(location),
                      trailing: Icon(Icons.chevron_right),
                    );
                  } else {
                    final robotIndex = index - children.length;
                    final robot = robots[robotIndex];
                    return ListTile(
                      title: Text(robot.name),
                      onTap: () => _navigateToRobot(robot),
                    );
                  }
                },
              ),
    );
  }
}
