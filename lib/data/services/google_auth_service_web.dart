import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:web/web.dart' as web;

import 'google_auth_service.dart';

Future<void>? _gisScriptFuture;

Future<void> _ensureGoogleIdentityScript() {
  if (_gisScriptFuture != null) return _gisScriptFuture!;
  final completer = Completer<void>();
  _gisScriptFuture = completer.future;

  final existing = web.document.getElementById('srolanhcity-gis-sdk');
  if (existing != null) {
    completer.complete();
    return completer.future;
  }

  final script =
      web.document.createElement('script') as web.HTMLScriptElement
        ..id = 'srolanhcity-gis-sdk'
        ..src = 'https://accounts.google.com/gsi/client'
        ..async = true
        ..defer = true;

  script.onload = ((web.Event _) {
    if (!completer.isCompleted) completer.complete();
  }).toJS;
  script.onerror = ((web.Event _) {
    _gisScriptFuture = null;
    if (!completer.isCompleted) {
      completer.completeError(StateError('Unable to load Google Identity SDK.'));
    }
  }).toJS;

  web.document.head?.appendChild(script);
  return completer.future;
}

Future<GoogleClientAuthOutcome> launchPlatformGoogleAuth({
  required String googleClientId,
  required String backendBaseUrl,
  String? currentAccessToken,
}) async {
  if (googleClientId.isEmpty) {
    return const GoogleClientAuthOutcome(unconfigured: true);
  }

  try {
    await _ensureGoogleIdentityScript().timeout(const Duration(seconds: 12));
  } catch (_) {
    return const GoogleClientAuthOutcome(
      errorMessage: 'Unable to reach Google Sign-In service.',
    );
  }

  final googleObj = globalContext['google'];
  if (googleObj == null || !googleObj.isA<JSObject>()) {
    return const GoogleClientAuthOutcome(
      errorMessage: 'Google Sign-In SDK is unavailable in this browser.',
    );
  }
  final accountsObj = (googleObj as JSObject)['accounts'];
  if (accountsObj == null || !accountsObj.isA<JSObject>()) {
    return const GoogleClientAuthOutcome(
      errorMessage: 'Google Accounts SDK is unavailable.',
    );
  }
  final oauth2Obj = (accountsObj as JSObject)['oauth2'];
  if (oauth2Obj == null || !oauth2Obj.isA<JSObject>()) {
    return const GoogleClientAuthOutcome(
      errorMessage: 'Google OAuth2 client is unavailable.',
    );
  }

  final completer = Completer<GoogleClientAuthOutcome>();

  void finish(GoogleClientAuthOutcome outcome) {
    if (!completer.isCompleted) {
      completer.complete(outcome);
    }
  }

  final config = JSObject();
  config['client_id'] = googleClientId.toJS;
  config['scope'] = 'openid email profile'.toJS;
  config['callback'] = ((JSObject response) {
    final errVal = response['error'];
    if (errVal != null && !errVal.isUndefinedOrNull) {
      final errStr = errVal.dartify()?.toString() ?? '';
      if (errStr == 'access_denied') {
        finish(const GoogleClientAuthOutcome(cancelled: true));
      } else {
        finish(GoogleClientAuthOutcome(errorMessage: 'Google OAuth error: $errStr'));
      }
      return;
    }
    final tokenVal = response['access_token'];
    final tokenStr = tokenVal != null && !tokenVal.isUndefinedOrNull
        ? tokenVal.dartify()?.toString() ?? ''
        : '';
    if (tokenStr.isEmpty) {
      finish(
        const GoogleClientAuthOutcome(
          errorMessage: 'Google did not return an access token.',
        ),
      );
      return;
    }
    finish(GoogleClientAuthOutcome(accessToken: tokenStr));
  }).toJS;
  config['error_callback'] = ((JSObject err) {
    final typeVal = err['type'];
    final typeStr = typeVal != null && !typeVal.isUndefinedOrNull
        ? typeVal.dartify()?.toString() ?? ''
        : '';
    if (typeStr == 'popup_closed') {
      finish(const GoogleClientAuthOutcome(cancelled: true));
    } else {
      finish(
        const GoogleClientAuthOutcome(
          errorMessage: 'Google Sign-In popup was blocked or closed.',
        ),
      );
    }
  }).toJS;

  try {
    final tokenClient = (oauth2Obj as JSObject).callMethod<JSObject>(
      'initTokenClient'.toJS,
      config,
    );
    final reqOpts = JSObject();
    reqOpts['prompt'] = 'select_account'.toJS;
    tokenClient.callMethod<JSAny?>('requestAccessToken'.toJS, reqOpts);
  } catch (_) {
    return const GoogleClientAuthOutcome(
      errorMessage: 'Failed to open Google Sign-In window.',
    );
  }

  return completer.future.timeout(
    const Duration(minutes: 2),
    onTimeout: () => const GoogleClientAuthOutcome(cancelled: true),
  );
}
