import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../domain/models/report_models.dart';
import 'file_helper.dart';

/// Resolves the backend base URL, rewriting `localhost`/`127.0.0.1` to the
/// Android emulator host loopback (`10.0.2.2`) when running on Android.
String resolveBackendBaseUrl(String rawUrl) {
  var trimmed = rawUrl.trim();
  while (trimmed.endsWith('/')) {
    trimmed = trimmed.substring(0, trimmed.length - 1);
  }
  if (trimmed.isEmpty) return '';

  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    final uri = Uri.tryParse(trimmed);
    if (uri != null && (uri.host == 'localhost' || uri.host == '127.0.0.1')) {
      return uri.replace(host: '10.0.2.2').toString();
    }
  }
  return trimmed;
}

class GuestAuthSession {
  const GuestAuthSession({
    required this.accessToken,
    required this.userId,
    this.refreshToken,
    this.role = UserRole.guest,
    this.khmerName,
    this.englishName,
    this.email,
    this.maskedPhone,
    this.homeProvinceCode,
    this.khmerHomeArea,
    this.englishHomeArea,
    this.avatarUrl,
    this.agencyCode,
  });

  final String accessToken;
  final String userId;
  final String? refreshToken;
  final UserRole role;
  final String? khmerName;
  final String? englishName;
  final String? email;
  final String? maskedPhone;
  final String? homeProvinceCode;
  final String? khmerHomeArea;
  final String? englishHomeArea;
  final String? avatarUrl;
  final String? agencyCode;
}

typedef AuthSessionPayload = GuestAuthSession;

class AuthApiResult {
  const AuthApiResult({
    this.session,
    this.otpDispatched = false,
    this.maskedPhone,
    this.pending = false,
    this.requiresTotp = false,
    this.unconfigured = false,
    this.rateLimited = false,
    this.conflict = false,
    this.networkError = false,
    this.statusCode,
    this.errorDetail,
  });

  final GuestAuthSession? session;
  final bool otpDispatched;
  final String? maskedPhone;
  final bool pending;
  final bool requiresTotp;
  final bool unconfigured;
  final bool rateLimited;
  final bool conflict;
  final bool networkError;
  final int? statusCode;
  final String? errorDetail;

  bool get isSuccess => session != null || otpDispatched;
}

class AuthorityQueueSnapshot {
  const AuthorityQueueSnapshot({
    required this.pendingCount,
    required this.criticalP5Count,
    required this.resolvedCount,
    required this.items,
  });

  final int pendingCount;
  final int criticalP5Count;
  final int resolvedCount;
  final List<CivicReport> items;
}

class CreateReportOutcome {
  const CreateReportOutcome({
    this.report,
    this.rejectedByAi = false,
    this.duplicatePhoto = false,
    this.khmerReason,
    this.englishReason,
  });

  final CivicReport? report;
  final bool rejectedByAi;
  final bool duplicatePhoto;
  final String? khmerReason;
  final String? englishReason;
}

class SupportApiResult {
  const SupportApiResult({
    this.affectedCitizens,
    this.joinedByCurrentUser,
    this.report,
  });

  final int? affectedCitizens;
  final bool? joinedByCurrentUser;
  final CivicReport? report;
}

class CivicBackendApiService {
  CivicBackendApiService({
    this.httpClient,
    String? baseUrl,
    String? initialAccessToken,
    String? initialRefreshToken,
  }) : _baseUrl = resolveBackendBaseUrl(baseUrl ?? _envBaseUrl),
       _accessToken = initialAccessToken,
       _refreshToken = initialRefreshToken;

  static const String _envBaseUrl = String.fromEnvironment('API_BASE_URL');
  static const Duration requestTimeout = Duration(seconds: 45);

  final http.Client? httpClient;
  final String _baseUrl;
  String? _accessToken;
  String? _refreshToken;
  void Function(GuestAuthSession session)? onSessionUpdated;
  void Function()? onSignedInSessionExpired;
  bool Function()? allowGuestFallbackProvider;
  String? Function()? deviceIdProvider;

  String get normalizedBaseUrl => _baseUrl;
  bool get isConfigured => _baseUrl.isNotEmpty;
  String? get accessToken => _accessToken;
  String? get refreshToken => _refreshToken;

  void setAccessToken(String? token) {
    final trimmed = token?.trim();
    _accessToken = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  void setRefreshToken(String? token) {
    final trimmed = token?.trim();
    _refreshToken = (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  Map<String, String> _headers({bool includeAuth = true}) => <String, String>{
    'Content-Type': 'application/json',
    if (includeAuth && _accessToken != null && _accessToken!.isNotEmpty)
      'Authorization': 'Bearer $_accessToken',
  };

  Uri _uri(String path, [Map<String, String>? queryParameters]) {
    final base = Uri.parse('$_baseUrl$path');
    if (queryParameters == null || queryParameters.isEmpty) return base;
    return base.replace(queryParameters: queryParameters);
  }

  Future<GuestAuthSession?> ensureGuestSession({String? deviceId}) async {
    if (!isConfigured) return null;
    final body = <String, dynamic>{
      if (deviceId != null && deviceId.trim().isNotEmpty)
        'device_id': deviceId.trim(),
    };
    final decoded = await _sendJson(
      method: 'POST',
      uri: _uri('/api/v1/auth/guest'),
      body: body,
      includeAuth: false,
      retryOnUnauthorized: false,
    );
    return _parseAuthSession(decoded);
  }

  GuestAuthSession? _parseAuthSession(Map<String, dynamic>? decoded) {
    if (decoded == null) return null;
    final token = decoded['access_token'] as String?;
    final userId = decoded['user_id'] as String?;
    if (token == null || token.isEmpty || userId == null || userId.isEmpty) {
      return null;
    }
    final nextRefresh = (decoded['refresh_token'] as String?)?.trim();
    if (nextRefresh != null && nextRefresh.isNotEmpty) {
      _refreshToken = nextRefresh;
    }
    _accessToken = token;
    final session = GuestAuthSession(
      accessToken: token,
      userId: userId,
      refreshToken: _refreshToken,
      role: UserRole.fromApiValue(decoded['role'] as String?),
      khmerName: decoded['khmer_name'] as String?,
      englishName: decoded['english_name'] as String?,
      email: decoded['email'] as String?,
      maskedPhone: decoded['masked_phone'] as String?,
      homeProvinceCode: decoded['home_province_code'] as String?,
      khmerHomeArea: decoded['khmer_home_area'] as String?,
      englishHomeArea: decoded['english_home_area'] as String?,
      avatarUrl: decoded['avatar_url'] as String?,
      agencyCode: decoded['agency_code'] as String?,
    );
    onSessionUpdated?.call(session);
    return session;
  }

  String? _extractErrorDetail(String rawBody) {
    final trimmed = rawBody.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is Map<String, dynamic>) {
        final detail = decoded['detail'];
        if (detail is String && detail.trim().isNotEmpty) {
          return detail.trim();
        }
        if (detail is List && detail.isNotEmpty) {
          final first = detail.first;
          if (first is Map<String, dynamic> && first['msg'] is String) {
            return (first['msg'] as String).trim();
          }
        }
        if (detail is Map<String, dynamic> && detail['message'] is String) {
          return (detail['message'] as String).trim();
        }
      }
    } catch (_) {}
    return null;
  }

  Future<AuthApiResult> _sendAuthRequest({
    required Uri uri,
    required Map<String, dynamic> body,
    bool includeGuestAuth = false,
  }) async {
    if (!isConfigured) {
      return const AuthApiResult(unconfigured: true);
    }
    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;
    try {
      final response = await _dispatch(
        client: client,
        method: 'POST',
        uri: uri,
        headers: _headers(includeAuth: includeGuestAuth),
        body: body,
      ).timeout(requestTimeout);

      final code = response.statusCode;
      if (code == 202) {
        return AuthApiResult(pending: true, statusCode: code);
      }
      if (code >= 200 && code < 300) {
        final decoded = response.body.trim().isEmpty
            ? <String, dynamic>{}
            : jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          final session = _parseAuthSession(decoded);
          if (session != null) {
            return AuthApiResult(session: session, statusCode: code);
          }
        }
        return AuthApiResult(
          statusCode: code,
          errorDetail: 'Unexpected authentication response from server.',
        );
      }

      final detail = _extractErrorDetail(response.body);
      final lowerDetail = (detail ?? '').toLowerCase();
      final requiresTotp =
          code == 401 &&
          (lowerDetail.contains('totp verification code is required') ||
              lowerDetail.contains('2fa'));
      return AuthApiResult(
        statusCode: code,
        errorDetail: detail,
        requiresTotp: requiresTotp,
        unconfigured: code == 503,
        rateLimited: code == 429,
        conflict: code == 409,
      );
    } catch (_) {
      return const AuthApiResult(
        networkError: true,
        errorDetail: 'Unable to reach authentication server.',
      );
    } finally {
      if (shouldClose) client.close();
    }
  }

  Future<GuestAuthSession?> refreshSession() async {
    if (!isConfigured || _refreshToken == null || _refreshToken!.isEmpty) {
      return null;
    }
    final decoded = await _sendJson(
      method: 'POST',
      uri: _uri('/api/v1/auth/refresh'),
      body: <String, dynamic>{'refresh_token': _refreshToken},
      includeAuth: false,
      retryOnUnauthorized: false,
    );
    final session = _parseAuthSession(decoded);
    if (session == null) {
      _refreshToken = null;
    }
    return session;
  }

  Future<String?> _prepareAvatarForSync(String? avatarPath) async {
    final trimmed = avatarPath?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.startsWith('data:image/') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final bytes = await readLocalFileBytes(trimmed);
    if (bytes == null || bytes.isEmpty) return null;
    var mime = 'image/jpeg';
    if (bytes.length >= 4 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47) {
      mime = 'image/png';
    } else if (bytes.length >= 12 &&
        bytes[0] == 0x52 &&
        bytes[1] == 0x49 &&
        bytes[2] == 0x46 &&
        bytes[3] == 0x46 &&
        bytes[8] == 0x57 &&
        bytes[9] == 0x45 &&
        bytes[10] == 0x42 &&
        bytes[11] == 0x50) {
      mime = 'image/webp';
    }
    return 'data:$mime;base64,${base64Encode(bytes)}';
  }

  Future<AuthApiResult> registerCitizen({
    required String identifier,
    required String password,
    required String khmerName,
    required String englishName,
    String? homeProvinceCode,
    String khmerHomeArea = '',
    String englishHomeArea = '',
    String? avatarPhotoPath,
    bool includeCurrentGuestToken = true,
  }) async {
    final preparedAvatar = await _prepareAvatarForSync(avatarPhotoPath);
    return _sendAuthRequest(
      uri: _uri('/api/v1/auth/register'),
      includeGuestAuth: includeCurrentGuestToken,
      body: <String, dynamic>{
        'identifier': identifier.trim(),
        'password': password,
        'khmer_name': khmerName.trim().isEmpty ? 'ពលរដ្ឋ' : khmerName.trim(),
        'english_name': englishName.trim().isEmpty
            ? 'Citizen'
            : englishName.trim(),
        if (homeProvinceCode != null && homeProvinceCode.trim().isNotEmpty)
          'home_province_code': homeProvinceCode.trim(),
        if (khmerHomeArea.trim().isNotEmpty)
          'khmer_home_area': khmerHomeArea.trim(),
        if (englishHomeArea.trim().isNotEmpty)
          'english_home_area': englishHomeArea.trim(),
        'avatar_url': ?preparedAvatar,
      },
    );
  }

  Future<AuthApiResult> loginCitizen({
    required String identifier,
    required String password,
  }) {
    return _sendAuthRequest(
      uri: _uri('/api/v1/auth/login'),
      includeGuestAuth: false,
      body: <String, dynamic>{
        'identifier': identifier.trim(),
        'password': password,
      },
    );
  }

  Future<AuthApiResult> requestPhoneOtpDetailed(String phoneNumber) async {
    if (!isConfigured) {
      return const AuthApiResult(unconfigured: true);
    }
    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;
    try {
      final response = await _dispatch(
        client: client,
        method: 'POST',
        uri: _uri('/api/v1/auth/phone/request-otp'),
        headers: _headers(includeAuth: false),
        body: <String, dynamic>{'phone_number': phoneNumber.trim()},
      ).timeout(requestTimeout);

      final code = response.statusCode;
      if (code >= 200 && code < 300) {
        String? masked;
        try {
          final decoded = jsonDecode(response.body);
          if (decoded is Map<String, dynamic>) {
            masked = decoded['masked_phone'] as String?;
          }
        } catch (_) {}
        return AuthApiResult(
          otpDispatched: true,
          maskedPhone: masked,
          statusCode: code,
        );
      }

      return AuthApiResult(
        statusCode: code,
        errorDetail: _extractErrorDetail(response.body),
        unconfigured: code == 503,
        rateLimited: code == 429,
      );
    } catch (_) {
      return const AuthApiResult(
        networkError: true,
        errorDetail: 'Unable to reach SMS verification server.',
      );
    } finally {
      if (shouldClose) client.close();
    }
  }

  Future<bool> requestPhoneOtp(String phoneNumber) async {
    final result = await requestPhoneOtpDetailed(phoneNumber);
    return result.otpDispatched;
  }

  Future<AuthApiResult> verifyPhoneOtpDetailed({
    required String phoneNumber,
    required String otpCode,
    required String khmerName,
    required String englishName,
    String? homeProvinceCode,
    String? avatarPhotoPath,
    bool includeCurrentGuestToken = true,
  }) async {
    final preparedAvatar = await _prepareAvatarForSync(avatarPhotoPath);
    return _sendAuthRequest(
      uri: _uri('/api/v1/auth/phone/verify'),
      includeGuestAuth: includeCurrentGuestToken,
      body: <String, dynamic>{
        'phone_number': phoneNumber.trim(),
        'otp_code': otpCode.trim(),
        'khmer_name': khmerName.trim().isEmpty ? 'ពលរដ្ឋ' : khmerName.trim(),
        'english_name': englishName.trim().isEmpty
            ? 'Citizen'
            : englishName.trim(),
        if (homeProvinceCode != null && homeProvinceCode.trim().isNotEmpty)
          'home_province_code': homeProvinceCode.trim(),
        'avatar_url': ?preparedAvatar,
      },
    );
  }

  Future<GuestAuthSession?> verifyPhoneOtp({
    required String phoneNumber,
    required String otpCode,
    required String khmerName,
    required String englishName,
  }) async {
    final result = await verifyPhoneOtpDetailed(
      phoneNumber: phoneNumber,
      otpCode: otpCode,
      khmerName: khmerName,
      englishName: englishName,
    );
    return result.session;
  }

  Future<AuthApiResult> loginWithGoogleToken({
    String? idToken,
    String? accessToken,
    String? homeProvinceCode,
    String? avatarPhotoPath,
    bool includeCurrentGuestToken = true,
  }) async {
    final preparedAvatar = await _prepareAvatarForSync(avatarPhotoPath);
    return _sendAuthRequest(
      uri: _uri('/api/v1/auth/google'),
      includeGuestAuth: includeCurrentGuestToken,
      body: <String, dynamic>{
        if (idToken != null && idToken.trim().isNotEmpty)
          'id_token': idToken.trim(),
        if (accessToken != null && accessToken.trim().isNotEmpty)
          'access_token': accessToken.trim(),
        if (homeProvinceCode != null && homeProvinceCode.trim().isNotEmpty)
          'home_province_code': homeProvinceCode.trim(),
        'avatar_url': ?preparedAvatar,
      },
    );
  }

  Future<AuthApiResult> exchangeGoogleBrowserTicket({
    required String ticketId,
    required String codeVerifier,
  }) {
    return _sendAuthRequest(
      uri: _uri('/api/v1/auth/google/exchange'),
      includeGuestAuth: false,
      body: <String, dynamic>{
        'ticket_id': ticketId.trim(),
        'code_verifier': codeVerifier.trim(),
      },
    );
  }

  Future<AuthApiResult> loginAuthority({
    required String email,
    required String password,
    String? totpCode,
  }) {
    final trimmedTotp = totpCode?.trim();
    return _sendAuthRequest(
      uri: _uri('/api/v1/auth/authority/login'),
      includeGuestAuth: false,
      body: <String, dynamic>{
        'email': email.trim(),
        'password': password,
        if (trimmedTotp != null && trimmedTotp.isNotEmpty)
          'totp_code': trimmedTotp,
      },
    );
  }

  Future<bool> logoutSession({String? refreshTokenOverride}) async {
    final tokenToRevoke = (refreshTokenOverride ?? _refreshToken)?.trim();
    _accessToken = null;
    _refreshToken = null;
    if (!isConfigured || tokenToRevoke == null || tokenToRevoke.isEmpty) {
      return true;
    }
    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;
    try {
      final resp = await _dispatch(
        client: client,
        method: 'POST',
        uri: _uri('/api/v1/auth/logout'),
        headers: _headers(includeAuth: false),
        body: <String, dynamic>{'refresh_token': tokenToRevoke},
      ).timeout(const Duration(seconds: 10));
      return resp.statusCode >= 200 && resp.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      if (shouldClose) client.close();
    }
  }

  Future<bool> updateRemoteProfile(UserProfile profile) async {
    if (!isConfigured || _accessToken == null || _accessToken!.isEmpty) {
      return false;
    }
    final rawPhone = profile.phoneNumber.trim();
    final rawAvatar = profile.avatarPhotoPath?.trim() ?? '';
    final preparedAvatar = rawAvatar.isEmpty
        ? null
        : await _prepareAvatarForSync(rawAvatar);
    final decoded = await _sendJson(
      method: 'PATCH',
      uri: _uri('/api/v1/auth/profile'),
      body: <String, dynamic>{
        'khmer_name': profile.khmerName,
        'english_name': profile.englishName,
        if (rawPhone.isEmpty)
          'clear_phone': true
        else if (!rawPhone.contains('*'))
          'phone_number': rawPhone,
        'khmer_home_area': profile.khmerHomeArea,
        'english_home_area': profile.englishHomeArea,
        if (profile.homeProvinceCode != null &&
            profile.homeProvinceCode!.trim().isNotEmpty)
          'home_province_code': profile.homeProvinceCode!.trim()
        else
          'clear_home_province': true,
        if (rawAvatar.isEmpty)
          'clear_avatar': true
        else
          'avatar_url': ?preparedAvatar,
      },
    );
    return decoded != null;
  }

  Future<AuthorityQueueSnapshot?> fetchAuthorityQueue({
    String? provinceCode,
  }) async {
    if (!isConfigured) return null;
    final query = <String, String>{
      if (provinceCode != null && provinceCode.trim().isNotEmpty)
        'province_code': provinceCode.trim(),
    };
    final decoded = await _sendJson(
      method: 'GET',
      uri: _uri('/api/v1/authority/queue', query.isEmpty ? null : query),
    );
    if (decoded == null) return null;
    final rawItems = decoded['items'];
    if (rawItems is! List) return null;
    final items = rawItems
        .whereType<Map<String, dynamic>>()
        .map(CivicReport.fromJson)
        .toList();
    return AuthorityQueueSnapshot(
      pendingCount: (decoded['pending_count'] as num?)?.toInt() ?? items.length,
      criticalP5Count: (decoded['critical_p5_count'] as num?)?.toInt() ?? 0,
      resolvedCount: (decoded['resolved_count'] as num?)?.toInt() ?? 0,
      items: items,
    );
  }

  Future<CivicReport?> dispatchAuthorityCrew({
    required String reportId,
    String crewCode = 'B-07',
  }) async {
    if (!isConfigured) return null;
    final encodedId = Uri.encodeComponent(reportId);
    final decoded = await _sendJson(
      method: 'POST',
      uri: _uri('/api/v1/authority/reports/$encodedId/dispatch'),
      body: <String, dynamic>{'crew_code': crewCode},
    );
    if (decoded == null) return null;
    return CivicReport.fromJson(decoded);
  }

  Future<CivicReport?> resolveAuthorityReport({
    required String reportId,
    String? crewCode,
    String? afterPhotoBase64,
    String fixedDurationKhmer = 'ជួសជុលរួចរាល់',
    String fixedDurationEnglish = 'Fixed & verified',
  }) async {
    if (!isConfigured) return null;
    final encodedId = Uri.encodeComponent(reportId);
    final decoded = await _sendJson(
      method: 'POST',
      uri: _uri('/api/v1/authority/reports/$encodedId/resolve'),
      body: <String, dynamic>{
        if (crewCode != null && crewCode.trim().isNotEmpty)
          'crew_code': crewCode.trim(),
        if (afterPhotoBase64 != null && afterPhotoBase64.isNotEmpty)
          'after_photo_base64': afterPhotoBase64,
        'fixed_duration_khmer': fixedDurationKhmer,
        'fixed_duration_english': fixedDurationEnglish,
      },
    );
    if (decoded == null) return null;
    return CivicReport.fromJson(decoded);
  }

  Future<List<CivicReport>?> fetchReportsViewport({
    double minLat = 9.9,
    double minLng = 102.3,
    double maxLat = 14.7,
    double maxLng = 107.7,
    double zoom = 15.0,
    bool includeResolved = true,
  }) async {
    if (!isConfigured) return null;
    final decoded = await _sendJson(
      method: 'GET',
      uri: _uri('/api/v1/reports', <String, String>{
        'min_lat': minLat.toString(),
        'min_lng': minLng.toString(),
        'max_lat': maxLat.toString(),
        'max_lng': maxLng.toString(),
        'zoom': zoom.toString(),
        'include_resolved': includeResolved.toString(),
      }),
    );
    if (decoded == null) return null;
    final pins = decoded['pins'];
    if (pins is! List) return null;
    final reports = <CivicReport>[];
    for (final pin in pins) {
      if (pin is Map<String, dynamic>) {
        final rawReport = pin['report'];
        if (rawReport is Map<String, dynamic>) {
          reports.add(CivicReport.fromJson(rawReport));
        }
      }
    }
    return reports;
  }

  /// Fetches lightweight map markers from `GET /api/v1/reports/markers`.
  Future<List<CivicReport>?> fetchReportMarkers({
    double minLat = 9.9,
    double minLng = 102.3,
    double maxLat = 14.7,
    double maxLng = 107.7,
    double zoom = 15.0,
    bool includeResolved = true,
  }) async {
    if (!isConfigured) return null;
    final decoded = await _sendJson(
      method: 'GET',
      uri: _uri('/api/v1/reports/markers', <String, String>{
        'min_lat': minLat.toString(),
        'min_lng': minLng.toString(),
        'max_lat': maxLat.toString(),
        'max_lng': maxLng.toString(),
        'zoom': zoom.toString(),
        'include_resolved': includeResolved.toString(),
      }),
    );
    if (decoded == null) return null;
    final rawMarkers = decoded['markers'];
    if (rawMarkers is! List) return null;
    final markers = <CivicReport>[];
    for (final item in rawMarkers) {
      if (item is Map<String, dynamic>) {
        markers.add(CivicReport.fromMarkerJson(item));
      }
    }
    return markers;
  }

  /// Fetches full report details (comments, timeline, presigned photos) on tap.
  Future<CivicReport?> fetchReportDetail(String reportId) async {
    if (!isConfigured) return null;
    final encodedId = Uri.encodeComponent(reportId);
    final decoded = await _sendJson(
      method: 'GET',
      uri: _uri('/api/v1/reports/$encodedId'),
    );
    if (decoded == null) return null;
    return CivicReport.fromJson(decoded);
  }

  Future<CivicReport?> createReport(
    CivicReport report, {
    String? photoVerificationToken,
    bool forceCreateNew = false,
  }) async {
    final outcome = await createReportDetailed(
      report,
      photoVerificationToken: photoVerificationToken,
      forceCreateNew: forceCreateNew,
    );
    return outcome.report;
  }

  Future<CreateReportOutcome> createReportDetailed(
    CivicReport report, {
    String? photoVerificationToken,
    bool forceCreateNew = false,
  }) async {
    if (!isConfigured) return const CreateReportOutcome();
    String? photoBase64;
    final photoPath = report.localPhotoPath;
    if (photoPath != null && photoPath.isNotEmpty) {
      final bytes = await readLocalFileBytes(photoPath);
      if (bytes != null && bytes.isNotEmpty) {
        photoBase64 = base64Encode(bytes);
      }
    }
    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;
    try {
      final response = await _dispatchWithAuthRetry(
        client: client,
        method: 'POST',
        uri: _uri('/api/v1/reports'),
        body: <String, dynamic>{
          'category': report.category.name,
          'khmer_title': report.khmerTitle,
          'english_title': report.englishTitle,
          'description': report.description,
          'lat': report.coordinates.latitude,
          'lng': report.coordinates.longitude,
          'province_code': report.provinceCode,
          'road_class': report.roadClass.name,
          'severity': report.severity,
          'is_anonymous': report.isAnonymous,
          'khmer_location': report.khmerLocation,
          'english_location': report.englishLocation,
          'location_verification_tier': ?report.locationVerificationTier?.name,
          'voice_transcript': ?report.voiceTranscript,
          'photo_base64': ?photoBase64,
          'photo_verification_token': ?photoVerificationToken,
          'exif_stripped': report.exifStripped,
          'force_create_new': forceCreateNew,
          'client_report_id': report.id,
        },
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body);
        if (decoded is Map<String, dynamic>) {
          return CreateReportOutcome(report: CivicReport.fromJson(decoded));
        }
        return const CreateReportOutcome();
      }
      if (response.statusCode == 422 || response.statusCode == 409) {
        final decoded = jsonDecode(response.body);
        final detail = decoded is Map<String, dynamic>
            ? decoded['detail']
            : null;
        if (detail is Map<String, dynamic>) {
          final code = detail['code'] as String?;
          if (code == 'not_civic_issue' || code == 'photo_required') {
            return CreateReportOutcome(
              rejectedByAi: true,
              khmerReason: detail['khmer_reason'] as String?,
              englishReason: detail['english_reason'] as String?,
            );
          }
          if (code == 'duplicate_photo') {
            return CreateReportOutcome(
              duplicatePhoto: true,
              khmerReason: detail['khmer_reason'] as String?,
              englishReason: detail['english_reason'] as String?,
            );
          }
        }
      }
      return const CreateReportOutcome();
    } catch (_) {
      return const CreateReportOutcome();
    } finally {
      if (shouldClose) client.close();
    }
  }

  Future<CivicReport?> quickEditReport({
    required String reportId,
    required String description,
    required int severity,
  }) async {
    if (!isConfigured) return null;
    final encodedId = Uri.encodeComponent(reportId);
    final decoded = await _sendJson(
      method: 'PATCH',
      uri: _uri('/api/v1/reports/$encodedId'),
      body: <String, dynamic>{'description': description, 'severity': severity},
    );
    if (decoded == null) return null;
    return CivicReport.fromJson(decoded);
  }

  Future<bool> withdrawReport(String reportId) async {
    if (!isConfigured) return false;
    final encodedId = Uri.encodeComponent(reportId);
    return _sendNoContent(
      method: 'DELETE',
      uri: _uri('/api/v1/reports/$encodedId'),
    );
  }

  Future<CivicReport?> rateReport({
    required String reportId,
    required int rating,
  }) async {
    if (!isConfigured) return null;
    final encodedId = Uri.encodeComponent(reportId);
    final decoded = await _sendJson(
      method: 'POST',
      uri: _uri('/api/v1/reports/$encodedId/rating'),
      body: <String, dynamic>{'rating': rating},
    );
    if (decoded == null) return null;
    return CivicReport.fromJson(decoded);
  }

  Future<SupportApiResult?> addSupport({
    required String reportId,
    required Map<String, dynamic> payload,
  }) async {
    if (!isConfigured) return null;
    final encodedId = Uri.encodeComponent(reportId);
    final decoded = await _sendJson(
      method: 'POST',
      uri: _uri('/api/v1/reports/$encodedId/support'),
      body: payload,
    );
    return _parseSupportResult(decoded);
  }

  Future<SupportApiResult?> removeSupport(String reportId) async {
    if (!isConfigured) return null;
    final encodedId = Uri.encodeComponent(reportId);
    final decoded = await _sendJson(
      method: 'DELETE',
      uri: _uri('/api/v1/reports/$encodedId/support'),
    );
    return _parseSupportResult(decoded);
  }

  SupportApiResult? _parseSupportResult(Map<String, dynamic>? decoded) {
    if (decoded == null) return null;
    final rawReport = decoded['report'];
    return SupportApiResult(
      affectedCitizens: (decoded['affected_citizens'] as num?)?.toInt(),
      joinedByCurrentUser: decoded['joined_by_current_user'] as bool?,
      report: rawReport is Map<String, dynamic>
          ? CivicReport.fromJson(rawReport)
          : null,
    );
  }

  Future<CitizenComment?> addComment({
    required String reportId,
    required Map<String, dynamic> payload,
  }) async {
    if (!isConfigured) return null;
    final encodedId = Uri.encodeComponent(reportId);
    final decoded = await _sendJson(
      method: 'POST',
      uri: _uri('/api/v1/reports/$encodedId/comments'),
      body: payload,
    );
    if (decoded == null) return null;
    return CitizenComment.fromJson(decoded);
  }

  Future<bool> deleteComment({
    required String reportId,
    required String commentId,
  }) async {
    if (!isConfigured) return false;
    final encodedReportId = Uri.encodeComponent(reportId);
    final encodedCommentId = Uri.encodeComponent(commentId);
    return _sendNoContent(
      method: 'DELETE',
      uri: _uri('/api/v1/reports/$encodedReportId/comments/$encodedCommentId'),
    );
  }

  Future<List<AlertItem>?> fetchAlerts() async {
    if (!isConfigured) return null;
    final decoded = await _sendJson(method: 'GET', uri: _uri('/api/v1/alerts'));
    final rawAlerts = decoded?['items'] ?? decoded?['alerts'];
    if (rawAlerts is! List) return null;
    return rawAlerts
        .whereType<Map<String, dynamic>>()
        .map(AlertItem.fromJson)
        .toList();
  }

  Future<bool> markAlertRead(String alertId) async {
    if (!isConfigured) return false;
    final encodedId = Uri.encodeComponent(alertId);
    return _sendNoContent(
      method: 'POST',
      uri: _uri('/api/v1/alerts/$encodedId/read'),
    );
  }

  Future<bool> markAllAlertsRead() async {
    if (!isConfigured) return false;
    return _sendNoContent(method: 'POST', uri: _uri('/api/v1/alerts/read-all'));
  }

  Future<bool> deleteAlert(String alertId) async {
    if (!isConfigured) return false;
    final encodedId = Uri.encodeComponent(alertId);
    return _sendNoContent(
      method: 'DELETE',
      uri: _uri('/api/v1/alerts/$encodedId'),
    );
  }

  Future<bool> restoreAlerts(List<String> alertIds) async {
    if (!isConfigured || alertIds.isEmpty) return false;
    return _sendNoContent(
      method: 'POST',
      uri: _uri('/api/v1/alerts/restore'),
      body: <String, dynamic>{'alert_ids': alertIds},
    );
  }

  Future<bool> clearAlerts({required String mode}) async {
    if (!isConfigured) return false;
    return _sendNoContent(
      method: 'DELETE',
      uri: _uri('/api/v1/alerts', <String, String>{'mode': mode}),
    );
  }

  Future<http.Response> _dispatchWithAuthRetry({
    required http.Client client,
    required String method,
    required Uri uri,
    Map<String, dynamic>? body,
    bool includeAuth = true,
    bool retryOnUnauthorized = true,
  }) async {
    var response = await _dispatch(
      client: client,
      method: method,
      uri: uri,
      headers: _headers(includeAuth: includeAuth),
      body: body,
    ).timeout(requestTimeout);
    if (response.statusCode == 401 && includeAuth && retryOnUnauthorized) {
      _accessToken = null;
      GuestAuthSession? refreshed;
      if (_refreshToken != null && _refreshToken!.isNotEmpty) {
        refreshed = await refreshSession();
      }
      if (refreshed == null) {
        final allowGuestFallback = allowGuestFallbackProvider?.call() ?? true;
        if (allowGuestFallback) {
          refreshed = await ensureGuestSession(
            deviceId: deviceIdProvider?.call(),
          );
        } else {
          _refreshToken = null;
          onSignedInSessionExpired?.call();
        }
      }
      if (refreshed != null) {
        response = await _dispatch(
          client: client,
          method: method,
          uri: uri,
          headers: _headers(includeAuth: true),
          body: body,
        ).timeout(requestTimeout);
      }
    }
    return response;
  }

  Future<Map<String, dynamic>?> _sendJson({
    required String method,
    required Uri uri,
    Map<String, dynamic>? body,
    bool includeAuth = true,
    bool retryOnUnauthorized = true,
  }) async {
    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;
    try {
      final response = await _dispatchWithAuthRetry(
        client: client,
        method: method,
        uri: uri,
        body: body,
        includeAuth: includeAuth,
        retryOnUnauthorized: retryOnUnauthorized,
      );
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return null;
      }
      if (response.body.trim().isEmpty) return <String, dynamic>{};
      final decoded = jsonDecode(response.body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    } finally {
      if (shouldClose) client.close();
    }
  }

  Future<bool> _sendNoContent({
    required String method,
    required Uri uri,
    Map<String, dynamic>? body,
  }) async {
    final client = httpClient ?? http.Client();
    final shouldClose = httpClient == null;
    try {
      final response = await _dispatchWithAuthRetry(
        client: client,
        method: method,
        uri: uri,
        body: body,
      );
      return response.statusCode >= 200 && response.statusCode < 300;
    } catch (_) {
      return false;
    } finally {
      if (shouldClose) client.close();
    }
  }

  Future<http.Response> _dispatch({
    required http.Client client,
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    Map<String, dynamic>? body,
  }) {
    final encodedBody = body == null ? null : jsonEncode(body);
    return switch (method) {
      'GET' => client.get(uri, headers: headers),
      'POST' => client.post(uri, headers: headers, body: encodedBody),
      'PATCH' => client.patch(uri, headers: headers, body: encodedBody),
      'DELETE' => client.delete(uri, headers: headers, body: encodedBody),
      _ => throw UnsupportedError('Unsupported HTTP method: $method'),
    };
  }
}
