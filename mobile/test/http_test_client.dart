import 'dart:convert';

import 'package:http/http.dart' as http;

class RecordedHttpRequest {
  RecordedHttpRequest({
    required this.method,
    required this.url,
    required this.headers,
    required this.bodyBytes,
  });

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final List<int> bodyBytes;

  String get body => utf8.decode(bodyBytes);

  Map<String, dynamic> get json {
    final decoded = jsonDecode(body);
    return Map<String, dynamic>.from(decoded as Map);
  }
}

/// Client HTTP simulé qui enregistre les requêtes et rend les réponses
/// fournies par [handler], y compris pour les envois multipart.
class ScriptedHttpClient extends http.BaseClient {
  ScriptedHttpClient(this.handler);

  final Future<http.Response> Function(RecordedHttpRequest request) handler;
  final List<RecordedHttpRequest> requests = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final bytes = await request.finalize().toBytes();
    final recorded = RecordedHttpRequest(
      method: request.method,
      url: request.url,
      headers: {for (final entry in request.headers.entries) entry.key.toLowerCase(): entry.value},
      bodyBytes: bytes,
    );
    requests.add(recorded);
    final response = await handler(recorded);
    return http.StreamedResponse(
      Stream<List<int>>.value(response.bodyBytes),
      response.statusCode,
      headers: response.headers,
      request: request,
    );
  }
}

http.Response jsonResponse(Object body, {int status = 200}) => http.Response(
      jsonEncode(body),
      status,
      headers: const {'content-type': 'application/json'},
    );
