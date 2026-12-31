import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';
import 'package:oh_my_astrbot/core/models/server_profile.dart';

/// Normalizes a user-supplied instance URL to the `/api/v1` root.
String normalizeAstrBotApiBaseUrl(String value) {
  var base = value.trim();
  if (base.isEmpty) {
    return base;
  }
  if (!base.startsWith('http://') && !base.startsWith('https://')) {
    base = 'https://$base';
  }
  while (base.endsWith('/')) {
    base = base.substring(0, base.length - 1);
  }
  if (base.endsWith('/api/v1')) {
    return base;
  }
  return '$base/api/v1';
}

String fingerprintOf(List<int> der) {
  final digest = sha256.convert(der).bytes;
  return digest
      .map((byte) => byte.toRadixString(16).padLeft(2, '0').toUpperCase())
      .join(':');
}

/// Builds a Dio client for one AstrBot instance.
///
/// HTTPS instances with a pinned SHA-256 fingerprint accept exactly that
/// certificate; global TLS verification is never disabled.
Dio createAstrBotDio(
  ServerProfile profile, {
  Duration connectTimeout = const Duration(seconds: 15),
  Duration receiveTimeout = const Duration(seconds: 90),
}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: normalizeAstrBotApiBaseUrl(profile.baseUrl),
      connectTimeout: connectTimeout,
      receiveTimeout: receiveTimeout,
      headers: {
        'Accept': 'application/json',
        'Accept-Language': 'zh-CN',
        'X-Client': 'oh-my-astrbot',
      },
    ),
  );
  if (profile.isHttps) {
    dio.httpClientAdapter = IOHttpClientAdapter(
      createHttpClient: () {
        final client = HttpClient()..connectionTimeout = connectTimeout;
        client.badCertificateCallback = (cert, host, port) {
          final pinned = profile.certFingerprint;
          if (pinned == null || pinned.isEmpty) {
            return false;
          }
          return fingerprintOf(cert.der) == pinned;
        };
        return client;
      },
    );
  }
  return dio;
}
