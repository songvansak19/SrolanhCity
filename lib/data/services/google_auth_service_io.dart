import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'google_auth_service.dart';

Future<GoogleClientAuthOutcome> launchPlatformGoogleAuth({
  required String googleClientId,
  required String backendBaseUrl,
  String? currentAccessToken,
}) async {
  if (backendBaseUrl.isEmpty) {
    return const GoogleClientAuthOutcome(unconfigured: true);
  }

  final uri = Uri.parse('$backendBaseUrl/api/v1/auth/google/ticket');
  final headers = <String, String>{
    'Content-Type': 'application/json',
    if (currentAccessToken != null && currentAccessToken.isNotEmpty)
      'Authorization': 'Bearer $currentAccessToken',
  };

  try {
    final response = await http
        .post(uri, headers: headers)
        .timeout(const Duration(seconds: 15));

    if (response.statusCode == 503) {
      return const GoogleClientAuthOutcome(unconfigured: true);
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return const GoogleClientAuthOutcome(
        errorMessage: 'Unable to start Google Sign-In session.',
      );
    }

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) {
      return const GoogleClientAuthOutcome(
        errorMessage: 'Invalid Google Sign-In response from server.',
      );
    }

    final ticketId = (decoded['ticket_id'] as String?)?.trim() ?? '';
    final codeVerifier = (decoded['code_verifier'] as String?)?.trim() ?? '';
    final authorizeUrl = (decoded['authorize_url'] as String?)?.trim() ?? '';
    final authUri = Uri.tryParse(authorizeUrl);
    if (ticketId.isEmpty || codeVerifier.isEmpty || authUri == null) {
      return const GoogleClientAuthOutcome(
        errorMessage: 'Incomplete Google Sign-In authorization parameters.',
      );
    }

    final launched = await launchUrl(
      authUri,
      mode: LaunchMode.externalApplication,
    );
    if (!launched) {
      return const GoogleClientAuthOutcome(
        errorMessage: 'Could not open browser for Google Sign-In.',
      );
    }

    return GoogleClientAuthOutcome(
      ticketId: ticketId,
      codeVerifier: codeVerifier,
    );
  } catch (_) {
    return const GoogleClientAuthOutcome(
      errorMessage: 'Network error while starting Google Sign-In.',
    );
  }
}
