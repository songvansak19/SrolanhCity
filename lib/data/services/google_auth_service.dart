import 'google_auth_service_web.dart'
    if (dart.library.io) 'google_auth_service_io.dart'
    as impl;

/// Outcome returned by the platform Google Sign-In launcher.
class GoogleClientAuthOutcome {
  const GoogleClientAuthOutcome({
    this.accessToken,
    this.idToken,
    this.ticketId,
    this.codeVerifier,
    this.cancelled = false,
    this.unconfigured = false,
    this.errorMessage,
  });

  final String? accessToken;
  final String? idToken;
  final String? ticketId;
  final String? codeVerifier;
  final bool cancelled;
  final bool unconfigured;
  final String? errorMessage;

  bool get hasDirectToken =>
      (idToken != null && idToken!.isNotEmpty) ||
      (accessToken != null && accessToken!.isNotEmpty);

  bool get hasBrowserTicket =>
      ticketId != null &&
      ticketId!.isNotEmpty &&
      codeVerifier != null &&
      codeVerifier!.isNotEmpty;
}

/// Injectable Google Sign-In adapter supporting Web GIS popup and IO browser OAuth.
abstract class GoogleAuthService {
  const GoogleAuthService();

  static const String envClientId = String.fromEnvironment('GOOGLE_CLIENT_ID');

  Future<GoogleClientAuthOutcome> requestGoogleAuth({
    required String backendBaseUrl,
    String? currentAccessToken,
  });
}

class PlatformGoogleAuthService extends GoogleAuthService {
  const PlatformGoogleAuthService({this.clientIdOverride});

  final String? clientIdOverride;

  @override
  Future<GoogleClientAuthOutcome> requestGoogleAuth({
    required String backendBaseUrl,
    String? currentAccessToken,
  }) {
    final resolvedClientId = (clientIdOverride ?? GoogleAuthService.envClientId)
        .trim();
    return impl.launchPlatformGoogleAuth(
      googleClientId: resolvedClientId,
      backendBaseUrl: backendBaseUrl.trim(),
      currentAccessToken: currentAccessToken,
    );
  }
}
