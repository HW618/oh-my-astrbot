import 'package:dio/dio.dart';

/// Base HTTP client wrapper for AstrBot OpenAPI (/api/v1).
class AstrBotApiClient {
  AstrBotApiClient({
    required String baseUrl,
    required String apiKey,
  }) : _dio = Dio(
          BaseOptions(
            baseUrl: baseUrl.endsWith('/')
                ? '${baseUrl}api/v1'
                : '$baseUrl/api/v1',
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 60),
            headers: {
              'Authorization': 'Bearer $apiKey',
              'Accept': 'application/json',
            },
          ),
        );

  final Dio _dio;

  Dio get raw => _dio;
}
