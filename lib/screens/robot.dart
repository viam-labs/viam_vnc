import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart';
import 'package:viam_sdk/protos/app/app.dart';
import 'package:viam_sdk/src/utils.dart'; // ignore: implementation_imports
import 'package:window_manager/window_manager.dart';

import '../helpers.dart';
import '../session.dart';

class RobotScreen extends StatefulWidget {
  final ViamSession _session;
  final Robot robot;

  const RobotScreen(this._session, this.robot, {super.key});

  @override
  State<StatefulWidget> createState() => _RobotState();
}

// ignore: constant_identifier_names
enum _LogType { STD_OUT, STD_ERR }

class _Log {
  final _LogType type;
  final String message;

  const _Log(this.type, this.message);
}

enum _State { init, connecting, connected, error }

class _VncConfig {
  final int port;
  final String? password;
  final bool? promptForAccess;

  const _VncConfig(this.port, this.password, this.promptForAccess);
}

class _RobotState extends State<RobotScreen> with WindowListener {
  _State _state = _State.init;

  final bool _useExternalVNC = true;
  bool _debugMode = false;

  final List<_Log> logs = [];
  final ScrollController _logsController = ScrollController();
  bool _scrolled = false;

  String? tunnelCmd;
  Process? tunnelProc;
  Process? vncProc;

  _VncConfig? _vncConfig;

  Future<void> start() async {
    try {
      await _connect();
    } on SessionExpiredException catch (err) {
      errLog(err.toString());
      setState(() {
        _state = _State.error;
      });
      if (mounted) await showSessionExpired(this.context);
    } catch (err) {
      errLog(err.toString());
      setState(() {
        _state = _State.error;
      });
    }
  }

  Future<void> _connect() async {
    setState(() {
      _state = _State.connecting;
    });
    if (_debugMode) {
      stdLog("DEBUG: Getting Viam CLI...");
    }
    final viamCLI = await getCLI();
    if (_debugMode) {
      stdLog("DEBUG: Done! Viam CLI located at: $viamCLI");
    }

    if (_debugMode) {
      stdLog(
        "DEBUG: Getting main part for machine with ID: ${widget.robot.id} ...",
      );
    }
    final parts = await widget._session.run(
      (viam) => viam.appClient.listRobotParts(widget.robot.id),
    );
    if (_debugMode) {
      stdLog("DEBUG: Got all parts, filtering for main...");
    }
    final mainPart = parts.firstWhere((part) => part.mainPart);
    if (_debugMode) {
      stdLog("DEBUG: Found main part!");
    }

    if (_debugMode) {
      stdLog("DEBUG: Destructuring machine config...");
    }
    final robotConfig = StructUtils(mainPart.robotConfig).toMap();
    if (_debugMode) {
      stdLog("DEBUG: Done!");
    }

    if (_debugMode) {
      stdLog("DEBUG: Obtaining VNC config...");
    }
    try {
      final config = await getVNCConfig(robotConfig);
      if (config.password.isNullOrEmpty && config.promptForAccess == null) {
        throw Exception(
          "VNC config must have one of password or prompt4access",
        );
      }
      if (_debugMode) {
        stdLog("DEBUG: Done!");
      }
      setState(() {
        _vncConfig = config;
      });
    } on SessionExpiredException {
      rethrow;
    } catch (err) {
      errLog(err.toString());
      setState(() {
        _state = _State.error;
      });
      return;
    }

    await startTunnel(viamCLI, mainPart);
    while (_state == _State.connecting) {
      await Future.delayed(Duration(milliseconds: 100));
    }
    if (_state != _State.connected) {
      return;
    }

    stdLog("Connected! Starting VNC viewer...");

    launchVNC();
  }

  Future<void> startTunnel(String viamCLI, RobotPart mainPart) async {
    if (_vncConfig == null) {
      setState(() {
        _state = _State.error;
      });
      return;
    }
    setState(() {
      _state = _State.connecting;
    });

    // Kill existing tunnels
    tunnelProc?.kill();
    try {
      _killExistingTunnel();
    } catch (e) {
      if (_debugMode) {
        errLog("Error killing potentially existing tunnel process: $e");
      }
    }

    bool needsHostUpdate = false;

    List<String> args = _debugMode ? ["--debug"] : [];
    args.addAll([
      "machine",
      "part",
      "tunnel",
      "--part",
      mainPart.id,
      "--destination-port",
      _vncConfig!.port.toString(),
      "--local-port",
      "5901",
    ]);
    setState(() {
      tunnelCmd = "$viamCLI ${args.join(" ")}";
    });
    stdLog("Starting tunnel to machine...");
    stdLog(tunnelCmd!);

    final proc = await Process.start(viamCLI, args, runInShell: false);
    setState(() {
      tunnelProc = proc;
    });
    // If the tunnel exits before connecting, stop waiting and show the error.
    // The most likely cause is that the CLI is no longer logged in (after
    // `viam logout`, or a login it couldn't renew): then ask the user to log
    // in again.
    proc.exitCode.then((code) async {
      bool stillWaiting() =>
          mounted && identical(proc, tunnelProc) && _state == _State.connecting;
      if (!stillWaiting()) return;
      final loggedIn = await isLoggedIn(viamCLI);
      if (!stillWaiting()) return;
      errLog("Tunnel exited with code $code before connecting.");
      setState(() {
        _state = _State.error;
      });
      if (!loggedIn && mounted) {
        errLog(const SessionExpiredException().toString());
        await showSessionExpired(this.context);
      }
    });
    tunnelProc!.stdout.transform(utf8.decoder).forEach((log) {
      if (log.contains("tunneling connections from local port")) {
        setState(() {
          _state = _State.connected;
        });
      } else if (log.contains("tunnel to client closed")) {
        setState(() {
          _state = _State.init;
        });
      }
      stdLog(log);
    });
    tunnelProc!.stderr.transform(utf8.decoder).forEach((log) {
      errLog(log);
      if (log.contains(
            "Failed to create listener listen tcp: lookup localhost",
          ) &&
          Platform.isWindows) {
        if (_debugMode) {
          stdLog("DEBUG: Adding localhost to hosts file");
        }
        needsHostUpdate = true;
      }
    });

    while (_state == _State.connecting) {
      if (needsHostUpdate) {
        try {
          await updateHosts();
          return await startTunnel(viamCLI, mainPart);
        } catch (err) {
          setState(() {
            _state = _State.error;
          });
          return;
        }
      }
      await Future.delayed(Duration(milliseconds: 100));
    }
  }

  Future<void> _killExistingTunnel() async {
    if (Platform.isWindows) {
      final netstat = await Process.run('netstat', ['-ano'], runInShell: true);
      final pids = <String>{};
      for (final line in netstat.stdout.toString().split('\n')) {
        if (line.contains(':5901 ') || line.contains(':5901\t')) {
          final parts = line.trim().split(RegExp(r'\s+'));
          if (parts.isNotEmpty) pids.add(parts.last.trim());
        }
      }
      for (final pid in pids) {
        final tasklist = await Process.run('tasklist', [
          '/fi',
          'PID eq $pid',
          '/fo',
          'csv',
          '/nh',
        ], runInShell: true);
        if (tasklist.stdout.toString().toLowerCase().contains('viam-cli')) {
          await Process.run('taskkill', ['/F', '/PID', pid], runInShell: true);
        }
      }
    } else {
      // macOS and Linux: lsof -F pc outputs 'p<pid>' and 'c<command>' lines
      final lsof = await Process.run('lsof', [
        '-i',
        ':5901',
        '-n',
        '-P',
        '-F',
        'pc',
      ]);
      String? currentPid;
      for (final line in lsof.stdout.toString().split('\n')) {
        if (line.startsWith('p')) {
          currentPid = line.substring(1).trim();
        } else if (line.startsWith('c') && currentPid != null) {
          if (line.substring(1).trim() == 'viam-cli') {
            await Process.run('kill', [currentPid]);
          }
          currentPid = null;
        }
      }
    }
  }

  Future<void> updateHosts() async {
    await setupHostsUpdater();
    final path = await getHostsUpdaterPath();
    if (path == null) {
      return;
    }
    final process = await Process.run(path, [], runInShell: true);
    if (process.exitCode == 0) {
      if (_debugMode) {
        stdLog("DEBUG: Successfully updated hosts file");
      }
      return;
    }
    errLog(process.stderr.toString());
    throw Exception("Could not update hosts");
  }

  @override
  void initState() {
    super.initState();
    windowManager.addListener(this);
    releaseResources();
  }

  @override
  void dispose() {
    releaseResources();
    windowManager.removeListener(this);
    super.dispose();
  }

  @override
  void onWindowClose() {
    super.onWindowClose();
    releaseResources();
  }

  void releaseResources() {
    tunnelProc?.kill();
    vncProc?.kill();
  }

  Future<void> launchVNC() async {
    String? vncExe = await getVNCPath();
    if (vncExe == null) {
      return errLog("Could not load RustDesk executable");
    }
    if (Platform.isMacOS) {
      vncExe = join(vncExe, "Contents", "MacOS", "RustDesk");
    }
    List<String> vncArgs = ["--connect", "127.0.0.1:5901"];
    if (_vncConfig!.promptForAccess == true) {
      vncArgs.addAll(['--option', 'approve-mode', 'click']);
    } else if (_vncConfig!.password.isNotNullNorEmpty) {
      vncArgs.addAll(['--password', _vncConfig!.password!]);
    } else {
      return errLog(
        "Reached a state without a password or prompt4access. Please reach out to support.",
      );
    }
    vncProc = await Process.start(vncExe, vncArgs);
    vncProc!.stdout.transform(utf8.decoder).forEach((log) {
      stdLog(log);
      _logsController.animateTo(
        _logsController.position.maxScrollExtent,
        duration: Duration(milliseconds: 100),
        curve: Curves.decelerate,
      );
    });
    vncProc!.stderr.transform(utf8.decoder).forEach((log) {
      errLog(log);
      _logsController.animateTo(
        _logsController.position.maxScrollExtent,
        duration: Duration(milliseconds: 100),
        curve: Curves.decelerate,
      );
    });
  }

  Future<_VncConfig> getVNCConfig(Map<String, dynamic> config) async {
    if (_debugMode) {
      stdLog("DEBUG: Extracting list of components from configuration...");
    }
    final components =
        config.putIfAbsent("components", () => []) as List<dynamic>;
    _VncConfig? vncConfig = _getVncConfigFromComponents(components);
    if (vncConfig != null) {
      return vncConfig;
    }

    final fragments =
        config.putIfAbsent("fragments", () => []) as List<dynamic>;
    if (fragments.isNotEmpty && _debugMode) {
      stdLog(
        "DEBUG: No rustdesk-server found in components. Checking fragments...",
      );
    }
    for (final fragment in fragments) {
      final frag = fragment as Map<String, dynamic>;
      final fragId = frag['id'] as String;
      if (_debugMode) {
        stdLog("DEBUG: Checking fragment with ID $fragId");
      }
      final fragConfig = await _getFragmentConfig(fragId);
      try {
        return await getVNCConfig(fragConfig);
      } catch (_) {
        continue;
      }
    }

    throw Exception("No valid RustDesk component/configuration found");
  }

  Future<Map<String, dynamic>> _getFragmentConfig(String id) async {
    final fragment = await widget._session.run(
      (viam) => viam.appClient.getFragment(id),
    );
    final configStruct = fragment.fragment;
    return StructUtils(configStruct).toMap();
  }

  _VncConfig? _getVncConfigFromComponents(List<dynamic> components) {
    if (_debugMode) {
      stdLog("DEBUG: Finding first rustdesk-server component...");
    }
    final vncComponent = components.firstWhere(
      (component) =>
          component["model"] == "viam:rustdesk-server:rustdesk-server",
      orElse: () => {},
    );
    if (vncComponent.isEmpty) {
      if (_debugMode) {
        stdLog("DEBUG: No rustdesk-server component found!");
      }
      return null;
    }
    if (_debugMode) {
      stdLog(
        "DEBUG: Done! Found rustdesk-server component! Getting component's attributes...",
      );
    }
    final attrs = vncComponent["attributes"];
    if (_debugMode) {
      stdLog("DEBUG: Done! Getting config from attributes...");
    }
    final port = attrs["port"] as double;
    final password = attrs["password"] as String?;
    final promptForAccess = attrs["prompt4access"] as bool?;
    if (_debugMode) {
      stdLog("DEBUG: Done! Returning config...");
    }
    return _VncConfig(port.toInt(), password, promptForAccess);
  }

  void stdLog(String log) {
    setState(() {
      logs.add(_Log(_LogType.STD_OUT, log));
    });
    if (!_scrolled) {
      _scrollLogsToEnd();
    }
  }

  void errLog(String log) {
    setState(() {
      logs.add(_Log(_LogType.STD_ERR, log));
    });
    if (!_scrolled) {
      _scrollLogsToEnd();
    }
  }

  void _scrollLogsToEnd() {
    _logsController.animateTo(
      _logsController.position.maxScrollExtent + 100,
      duration: Duration(milliseconds: 100),
      curve: Curves.decelerate,
    );
  }

  Widget logsContainer(BuildContext context, Widget logsList) {
    if (_state == _State.connected && _useExternalVNC) {
      return Expanded(child: SelectionArea(child: logsList));
    } else {
      return Container(
        height: 200,
        decoration:
            (_state != _State.init)
                ? BoxDecoration(
                  border: Border(
                    top: BorderSide(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                )
                : null,
        child: SelectionArea(child: logsList),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    String title = "Connect to ${widget.robot.name}";
    switch (_state) {
      case _State.connecting:
        title = "Connecting to ${widget.robot.name}";
      case _State.connected:
        title = "Connected to ${widget.robot.name}";
      default:
        title = "Connect to ${widget.robot.name}";
    }

    List<Widget> body = [];
    switch (_state) {
      case _State.init:
        body = [
          Table(
            columnWidths: {
              0: IntrinsicColumnWidth(),
              1: IntrinsicColumnWidth(),
            },
            children: [
              TableRow(
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text("Use external VNC viewer"),
                      Text(
                        "This may be faster, but will open an additional program on your device.",
                        style: TextStyle(fontSize: 10),
                      ),
                    ],
                  ),
                  Switch.adaptive(value: _useExternalVNC, onChanged: null),
                ],
              ),
              TableRow(
                children: [
                  Text("Enable debug logs"),
                  Switch.adaptive(
                    value: _debugMode,
                    onChanged:
                        (isOn) => setState(() {
                          _debugMode = isOn;
                        }),
                  ),
                ],
              ),
            ],
          ),
          TextButton(onPressed: start, child: Text("Connect")),
        ];
      case _State.connecting:
        body = [
          Expanded(child: Center(child: CircularProgressIndicator.adaptive())),
          Padding(
            padding: EdgeInsets.all(4),
            child: Row(
              children: [
                Text("Tunnel command: "),
                Flexible(
                  child: Container(
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      border: Border.all(color: Colors.grey),
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                    ),
                    child: Text(
                      "viam-cli ${(tunnelCmd?.split("viam-cli")?..removeAt(0))?.join("") ?? ""}",
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final viamCli = await getCLI();
                    Clipboard.setData(
                      ClipboardData(
                        text: tunnelCmd!.replaceAll(viamCli, '"$viamCli"'),
                      ),
                    );
                  },
                  child: Text("Copy"),
                ),
              ],
            ),
          ),
        ];
      case _State.connected:
        body = [
          Expanded(
            child: Center(
              child: Text("Connected!", textAlign: TextAlign.center),
            ),
          ),
        ];
      case _State.error:
        body = [
          Expanded(
            child: Center(
              child: Text(
                "Encountered error trying to connect.\nPlease check the logs for more info.",
                style: TextStyle(color: Theme.of(context).colorScheme.error),
                textAlign: TextAlign.center,
              ),
            ),
          ),
          TextButton(onPressed: start, child: Text("Try again")),
        ];
    }
    body.add(
      logsContainer(
        context,
        NotificationListener<UserScrollNotification>(
          onNotification: (notification) {
            setState(() {
              _scrolled = true;
            });
            return false;
          },
          child: ListView.builder(
            controller: _logsController,
            itemCount: logs.length,
            itemBuilder: (_, index) {
              final l = logs[index];
              return ListTile(
                title: Text(
                  l.message,
                  style: TextStyle(
                    color:
                        l.type == _LogType.STD_ERR
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).textTheme.bodyMedium?.color ??
                                Colors.black,
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );

    Widget? pinLogsButton;
    if (_scrolled) {
      pinLogsButton = FloatingActionButton(
        onPressed: () {
          setState(() {
            _scrolled = false;
          });
          _scrollLogsToEnd();
        },
        child: Icon(Icons.arrow_downward_rounded),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          if (_state == _State.connected && _useExternalVNC)
            TextButton(
              onPressed: launchVNC,
              child: const Text("Relaunch VNC Viewer"),
            ),
        ],
      ),
      floatingActionButton: pinLogsButton,
      body: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: body,
      ),
    );
  }
}
