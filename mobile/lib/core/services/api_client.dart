import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:allo/core/errors/app_failure.dart';

typedef AccessTokenProvider = Future<String?> Function();

class ApiResponse {
  const ApiResponse(this.statusCode, this.body);

  final int statusCode;
  final String body;

  /// Corps interprété comme un objet JSON, ou null s'il n'en est pas un.
  Map<String, dynamic>? get jsonMap {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }
}

/// Client HTTP du backend FastAPI. Il ajoute le jeton Supabase de
/// l'utilisateur, convertit tout échec en [AppFailure] et ne connaît AUCUNE
/// route : les chemins viennent de `VoiceRelayContract` / `CallsContract`.
/// Les clés Deepgram, Gemini et VoiceStudio ne passent jamais par l'application.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    required this.accessToken,
    http.Client? httpClient,
    this.timeout = const Duration(seconds: 90),
  }) : _http = httpClient ?? http.Client();

  final String baseUrl;
  final AccessTokenProvider accessToken;
  final Duration timeout;
  final http.Client _http;

  Uri _uri(String path) {
    if (baseUrl.isEmpty) throw AppFailure.notConfigured('Le serveur backend');
    final base = baseUrl.replaceFirst(RegExp(r'/+$'), '');
    return Uri.parse('$base$path');
  }

  Future<Map<String, String>> _headers({bool json = false}) async {
    final token = await accessToken();
    if (token == null || token.isEmpty) throw AppFailure.unauthorized();
    return {
      'Authorization': 'Bearer $token',
      'Accept': 'application/json',
      if (json) 'Content-Type': 'application/json',
    };
  }

  Future<ApiResponse> get(String path) => _guard(() async {
        final headers = await _headers();
        return _http.get(_uri(path), headers: headers);
      });

  Future<ApiResponse> post(String path, {Map<String, dynamic>? body}) =>
      _guard(() async {
        final headers = await _headers(json: body != null);
        return _http.post(
          _uri(path),
          headers: headers,
          body: body == null ? null : jsonEncode(body),
        );
      });

  Future<ApiResponse> patch(String path, {Map<String, dynamic>? body}) =>
      _guard(() async {
        final headers = await _headers(json: body != null);
        return _http.patch(
          _uri(path),
          headers: headers,
          body: body == null ? null : jsonEncode(body),
        );
      });

  Future<ApiResponse> delete(String path) => _guard(() async {
        final headers = await _headers();
        return _http.delete(_uri(path), headers: headers);
      });

  Future<ApiResponse> postMultipart(
    String path, {
    required Map<String, String> fields,
    required List<http.MultipartFile> files,
    Duration? requestTimeout,
  }) =>
      _guard(
        () async {
          final request = http.MultipartRequest('POST', _uri(path))
            ..headers.addAll(await _headers())
            ..fields.addAll(fields)
            ..files.addAll(files);
          final streamed = await _http.send(request);
          return http.Response.fromStream(streamed);
        },
        requestTimeout: requestTimeout,
      );

  Future<ApiResponse> _guard(
    Future<http.Response> Function() call, {
    Duration? requestTimeout,
  }) async {
    try {
      final response =
          await call().timeout(requestTimeout ?? timeout);
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw AppFailure.fromStatus(response.statusCode);
      }
      return ApiResponse(response.statusCode, response.body);
    } on AppFailure {
      rethrow;
    } catch (error) {
      throw AppFailure.from(error);
    }
  }

  void dispose() => _http.close();
}
