import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';

import '../../core/constants/osmium_constants.dart';
import '../engine/platform_bridge.dart';

class MobileUpdate {
  const MobileUpdate(
    this.version,
    this.announcementId,
    this.notes,
    this.downloadUri,
  );

  final String version;
  final String announcementId;
  final String notes;
  final Uri? downloadUri;
}

class AppStoreListingUnavailable implements Exception {
  const AppStoreListingUnavailable();
}

class MobileUpdateService {
  static final _client = Dio(
    BaseOptions(
      baseUrl: OsmiumConstants.defaultApiBaseUrl,
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
      followRedirects: false,
      headers: const {'X-Client-Version': OsmiumConstants.protocolVersion},
    ),
  );

  static Future<MobileUpdate?> check(
    PlatformBridge bridge, {
    required String baseUrl,
  }) async {
    if (Platform.isIOS) {
      return _checkAppStore(await bridge.getAppStoreInfo());
    }
    final installed = await bridge.getAppVersionCode();
    return installed == null
        ? null
        : _checkAndroid(installed, baseUrl: baseUrl);
  }

  static Future<MobileUpdate?> _checkAndroid(
    int installedVersionCode, {
    String? baseUrl,
  }) async {
    var effectiveBase = (baseUrl ?? OsmiumConstants.defaultApiBaseUrl).trim();
    while (effectiveBase.endsWith('/')) {
      effectiveBase = effectiveBase.substring(0, effectiveBase.length - 1);
    }
    if (effectiveBase.isEmpty) {
      effectiveBase = OsmiumConstants.defaultApiBaseUrl;
    }
    final response = await _client.get<Map<String, dynamic>>(
      '$effectiveBase/api/update',
      queryParameters: {'platform': 'android', 'lang': 'zh-CN'},
    );
    final manifest = response.data;
    final release = manifest?['data'];
    if (manifest?['ok'] != true) {
      throw const FormatException('Invalid update response');
    }
    if (release == null) return null;
    if (release is! Map<String, dynamic>) {
      throw const FormatException('Invalid Android release data');
    }

    final version = release['version'];
    final versionCode = release['versionCode'];
    if (version is! String ||
        !RegExp(r'^(0|[1-9]\d{0,8})(\.(0|[1-9]\d{0,8})){2,3}$')
            .hasMatch(version) ||
        versionCode is! int ||
        versionCode < 1 ||
        versionCode > 2147483647) {
      throw const FormatException('Invalid Android release version');
    }
    if (versionCode <= installedVersionCode) return null;

    final downloads = release['downloads'];
    final link = downloads is Map<String, dynamic> ? downloads['apk'] : null;
    final uri = link is String ? Uri.tryParse(link) : null;
    final notes = release['notes'];
    return MobileUpdate(
      version,
      versionCode.toString(),
      notes is String ? notes.trim() : '',
      uri != null &&
              uri.scheme == 'https' &&
              uri.host.isNotEmpty &&
              uri.userInfo.isEmpty
          ? uri
          : null,
    );
  }

  static final _appStoreClient = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 5),
    ),
  );
  static final _versionPattern = RegExp(r'^\d{1,9}(\.\d{1,9}){0,3}$');

  static Future<MobileUpdate?> _checkAppStore(
    Map<String, String>? installed,
  ) async {
    final bundleId = installed?['bundleId'] ?? '';
    final version = installed?['version'] ?? '';
    if (bundleId.isEmpty || !_versionPattern.hasMatch(version)) {
      throw const FormatException('Missing installed iOS version');
    }
    final response = await _appStoreClient.get<String>(
      'https://itunes.apple.com/lookup',
      options: Options(responseType: ResponseType.plain),
      queryParameters: {
        'bundleId': bundleId,
        'country': installed?['region'] ?? 'US',
        'entity': 'software',
      },
    );
    final payload = jsonDecode(response.data ?? '');
    final results = payload is Map ? payload['results'] : null;
    if (results is! List) {
      throw const FormatException('Invalid App Store response');
    }
    for (final item in results.whereType<Map<String, dynamic>>()) {
      if (item['bundleId'] != bundleId) continue;
      final latest = item['version'];
      final link = item['trackViewUrl'];
      final uri = link is String ? Uri.tryParse(link) : null;
      if (latest is! String ||
          !_versionPattern.hasMatch(latest) ||
          uri == null ||
          uri.scheme != 'https' ||
          uri.host != 'apps.apple.com' ||
          uri.userInfo.isNotEmpty) {
        throw const FormatException('Invalid iOS release data');
      }
      if (!_isNewer(latest, version)) return null;
      final notes = item['releaseNotes'];
      return MobileUpdate(
        latest,
        'ios:$latest',
        notes is String ? notes.trim() : '',
        uri,
      );
    }
    throw const AppStoreListingUnavailable();
  }

  static bool _isNewer(String latest, String installed) {
    final available = latest.split('.').map(int.parse).toList();
    final current = installed.split('.').map(int.parse).toList();
    for (var i = 0; i < 4; i++) {
      final a = i < available.length ? available[i] : 0;
      final b = i < current.length ? current[i] : 0;
      if (a != b) return a > b;
    }
    return false;
  }
}
