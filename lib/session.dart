import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:grpc/grpc.dart';
import 'package:viam_sdk/viam_sdk.dart';

import 'screens/login.dart';

/// Thrown when the user is no longer logged in to Viam: the login expired and
/// couldn't be renewed, or the user logged out with `viam logout`.
class SessionExpiredException implements Exception {
  const SessionExpiredException();

  @override
  String toString() =>
      "You're no longer logged in to Viam. Please log in again.";
}

/// The app's connection to Viam, kept on a current access token.
///
/// The token comes from the Viam CLI and lasts 24 hours. `viam login
/// print-access-token` hands back the cached token even after it expires, but
/// `viam login` renews an expired token with the stored refresh token, without
/// a browser. The SDK fixes the token into its channel when the client is
/// built, so renewing means building a new client.
class ViamSession {
  final String _viamCLI;
  Viam _viam;
  DateTime? _expiry;
  Future<void>? _renewing;

  ViamSession._(this._viamCLI, String token)
    : _viam = Viam.withAccessToken(token),
      _expiry = _tokenExpiry(token);

  /// Starts a session from the CLI's login, renewing an expired token.
  /// Returns null if the user isn't logged in or the login can't be renewed.
  static Future<ViamSession?> start(String viamCLI) async {
    final token = await _obtainToken(viamCLI);
    return token == null ? null : ViamSession._(viamCLI, token);
  }

  /// Runs a call against the app API on a current token. If the token is
  /// about to expire it's renewed first; if the server rejects it anyway, it's
  /// renewed and the call is tried once more.
  ///
  /// Throws [SessionExpiredException] if the token can't be renewed.
  Future<T> run<T>(Future<T> Function(Viam viam) call) async {
    if (_expiresWithin(_expiry, const Duration(seconds: 30))) {
      await _renew();
    }
    try {
      return await call(_viam);
    } on GrpcError catch (e) {
      if (e.code != StatusCode.unauthenticated) rethrow;
    }
    await _renew();
    try {
      return await call(_viam);
    } on GrpcError catch (e) {
      if (e.code == StatusCode.unauthenticated) {
        throw const SessionExpiredException();
      }
      rethrow;
    }
  }

  Future<void> _renew() =>
      _renewing ??= _doRenew().whenComplete(() => _renewing = null);

  Future<void> _doRenew() async {
    final token = await _obtainToken(_viamCLI);
    if (token == null) {
      throw const SessionExpiredException();
    }
    _viam = Viam.withAccessToken(token);
    _expiry = _tokenExpiry(token);
  }
}

/// Gets an unexpired access token from the CLI, renewing it if needed.
/// Returns null if the user isn't logged in or the login can't be renewed.
Future<String?> _obtainToken(String viamCLI) async {
  final token = await _printAccessToken(viamCLI);
  if (token == null) {
    return null; // Not logged in; renewing would start a browser login.
  }
  if (!_expiresWithin(_tokenExpiry(token), Duration.zero)) {
    return token;
  }

  // If the refresh token is rejected, `viam login` falls back to a browser
  // login and waits for it. Don't wait in the background: give up and let the
  // user log in from the login screen.
  final process = await Process.start(viamCLI, [
    'login',
    '--disable-browser-open',
  ]);
  process.stdout.drain<void>();
  process.stderr.drain<void>();
  final exitCode = await process.exitCode.timeout(
    const Duration(seconds: 20),
    onTimeout: () {
      process.kill();
      return -1;
    },
  );
  if (exitCode != 0) {
    return null;
  }

  final renewed = await _printAccessToken(viamCLI);
  if (renewed == null || _expiresWithin(_tokenExpiry(renewed), Duration.zero)) {
    return null;
  }
  return renewed;
}

/// Whether the CLI still has a saved login. `viam logout` removes it, and so
/// does a failed attempt to renew an expired login.
Future<bool> isLoggedIn(String viamCLI) async =>
    await _printAccessToken(viamCLI) != null;

Future<String?> _printAccessToken(String viamCLI) async {
  final result = await Process.run(viamCLI, ['login', 'print-access-token']);
  if (result.exitCode != 0) {
    return null;
  }
  final token = result.stdout.toString().trim();
  return token.isEmpty ? null : token;
}

/// Reads the `exp` claim of a JWT. Returns null if the token can't be read.
DateTime? _tokenExpiry(String token) {
  try {
    final payload = token.split('.')[1];
    final claims =
        jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(payload))))
            as Map<String, dynamic>;
    final exp = claims['exp'];
    return exp is num
        ? DateTime.fromMillisecondsSinceEpoch(exp.toInt() * 1000)
        : null;
  } catch (_) {
    return null;
  }
}

bool _expiresWithin(DateTime? expiry, Duration margin) =>
    expiry != null && DateTime.now().add(margin).isAfter(expiry);

/// Tells the user their login expired and sends them back to the login screen.
Future<void> showSessionExpired(BuildContext context) async {
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder:
        (dialogContext) => AlertDialog(
          title: const Text('Logged out of Viam'),
          content: Text(const SessionExpiredException().toString()),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Log in'),
            ),
          ],
        ),
  );
  if (!context.mounted) return;
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => const LoginScreen()),
    (_) => false,
  );
}

/// An error message with a button to try again, for screens whose data
/// failed to load.
class LoadError extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;

  const LoadError(this.error, {required this.onRetry, super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'Could not load from Viam:\n$error',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
            textAlign: TextAlign.center,
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}
