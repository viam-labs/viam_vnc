import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';

import '../helpers.dart';
import '../session.dart';
import 'list_orgs.dart';
import 'settings.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<StatefulWidget> createState() => _LoginState();
}

class _LoginState extends State<LoginScreen> {
  bool _isLoading = true;
  String loadingText = "";
  late String viamCLI;
  String loginText = "";
  String errorText = "";
  bool _isLoggingIn = false;

  @override
  void initState() {
    super.initState();
    _initState();
  }

  Future<void> _initState() async {
    setState(() {
      loadingText = "Preparing Viam tools...";
    });
    try {
      viamCLI = await getCLI();
    } catch (err) {
      setState(() {
        loadingText = "";
        errorText = err.toString();
      });
    }
    setState(() {
      loadingText = "Setting up VNC viewer...";
    });
    try {
      await setupVNC();
    } catch (err) {
      setState(() {
        loadingText = "";
        errorText = err.toString();
      });
    }

    setState(() {
      loadingText = "Checking if logged in...";
    });
    // Renews an expired login with the CLI's refresh token if it can.
    final session = await ViamSession.start(viamCLI);
    if (session == null) {
      setState(() {
        _isLoading = false;
      });
    } else {
      navigateToOrgs(session);
    }
  }

  Future<void> onPressed() async {
    setState(() {
      _isLoggingIn = true;
    });
    final process = await Process.start(viamCLI, ["login"]);
    process.stdout.transform(utf8.decoder).listen((event) {
      setState(() {
        loginText += event;
      });
    });
    process.stderr.transform(utf8.decoder).listen((event) {
      setState(() {
        errorText += event;
      });
    });
    final session =
        await process.exitCode == 0 ? await ViamSession.start(viamCLI) : null;
    if (session != null) {
      navigateToOrgs(session);
    } else {
      setState(() {
        _isLoading = false;
        _isLoggingIn = false;
      });
    }
  }

  void navigateToOrgs(ViamSession session) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(builder: (_) => ListOrgsScreen(session)),
    );
  }

  Future<void> showSettings(BuildContext context) async {
    return showDialog(
      context: context,
      builder: (context) {
        return SimpleDialog(children: [SettingsScreen(isLoggedIn: false)]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        actions: [
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () {
              showSettings(context);
            },
          ),
        ],
      ),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children:
              _isLoading
                  ? [CircularProgressIndicator.adaptive(), Text(loadingText)]
                  : [
                    Text(loginText.replaceAll("Info: ", "")),
                    Text(
                      errorText,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                    TextButton(
                      onPressed: _isLoggingIn ? null : onPressed,
                      child: Text("Login"),
                    ),
                  ],
        ),
      ),
    );
  }
}
