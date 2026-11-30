import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:sitepyoe/core/constants/app_constants.dart';
import 'package:sitepyoe/core/network/api_client.dart';
import 'package:sitepyoe/core/services/auth_service.dart';

class _FallbackTestHttpClient extends http.BaseClient {
  final List<Uri> requestedUris = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestedUris.add(request.url);
    if (request.url.host == 'sntm.addtotechmm.com') {
      throw const SocketException('Simulated transient DNS/TLS failure');
    }
    if (request.url.path == '/api/v1/products') {
      final bytes = utf8.encode(jsonEncode({'success': true, 'data': []}));
      return http.StreamedResponse(Stream.value(bytes), 200);
    }
    final errBytes = utf8.encode(jsonEncode({
      'success': false,
      'message': 'Endpoint ${request.method} ${request.url.path} not found',
    }));
    return http.StreamedResponse(Stream.value(errBytes), 404);
  }
}

class _StubAuthService extends AuthService {
  @override
  Future<String?> ensureValidToken() async => 'test-token';

  @override
  String? get accessToken => 'test-token';
}

void main() {
  tearDown(() async {
    await AppConstants.resetBaseUrl();
  });

  group('AppConstants & ApiClient fallback URL regression', () {
    test('setResolvedBaseUrlFromFallback strips endpoint and queryParams from fallbackUri', () {
      AppConstants.setResolvedApiBaseUrl('https://sntm.addtotechmm.com/api/v1');

      final original = Uri.parse('${AppConstants.apiBaseUrl}/products').replace(
        queryParameters: {'branchId': '64b67172-0000-0000-0000-000000000001'},
      );
      final fallback = AppConstants.getFallbackUri(original);
      expect(fallback, isNotNull);
      expect(fallback!.host, '206.189.43.23');

      AppConstants.setResolvedBaseUrlFromFallback(fallback);

      expect(AppConstants.apiBaseUrl, 'http://206.189.43.23/api/v1');
      final subsequentUri = Uri.parse('${AppConstants.apiBaseUrl}/products');
      expect(subsequentUri.path, '/api/v1/products');
      expect(subsequentUri.hasQuery, isFalse);
    });

    test('sanitizeApiUrl strips accidental query strings and fragments before appending /api/v1', () {
      expect(
        AppConstants.sanitizeApiUrl('http://206.189.43.23:80/api/v1?branchId=123#frag'),
        'http://206.189.43.23:80/api/v1',
      );
      expect(
        AppConstants.sanitizeApiUrl('https://sntm.addtotechmm.com/?foo=bar'),
        'https://sntm.addtotechmm.com/api/v1',
      );
    });

    test('ApiClient fallback after query-param request keeps subsequent GET /products path intact', () async {
      AppConstants.setResolvedApiBaseUrl('https://sntm.addtotechmm.com/api/v1');
      final httpClient = _FallbackTestHttpClient();
      final apiClient = ApiClient(authService: _StubAuthService(), client: httpClient);

      // Simulate fallback via setResolvedBaseUrlFromFallback as triggered on Android
      final firstUri = Uri.parse('${AppConstants.apiBaseUrl}/products')
          .replace(queryParameters: {'branchId': 'branch-uuid-1'});
      final fallback = AppConstants.getFallbackUri(firstUri)!;
      final fallbackRes = await httpClient.get(fallback);
      expect(fallbackRes.statusCode, 200);
      AppConstants.setResolvedBaseUrlFromFallback(fallback);

      // Next request without queryParams must still resolve to /api/v1/products (not /api/v1)
      await apiClient.get('/products');
      expect(httpClient.requestedUris.last.path, '/api/v1/products');
      expect(httpClient.requestedUris.last.hasQuery, isFalse);
    });
  });
}
