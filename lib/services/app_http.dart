import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../app_version.dart';

/// Small shared HTTP helper for service calls.
/// Keeps timeouts/headers consistent and provides light retry for transient
/// network failures. UI features that need richer caching can layer on top.
class AppHttp {
  AppHttp({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const defaultTimeout = Duration(seconds: 12);

  Map<String, String> get defaultHeaders => const {
        'Accept': 'application/json',
        'User-Agent': kAppUserAgent,
      };

  Future<http.Response> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = defaultTimeout,
    int retries = 1,
  }) async {
    Object? lastError;
    for (var attempt = 0; attempt <= retries; attempt++) {
      try {
        final res = await _client
            .get(uri, headers: {...defaultHeaders, ...?headers})
            .timeout(timeout);
        if (attempt < retries && _isTransientStatus(res.statusCode)) {
          await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
          continue;
        }
        return res;
      } on TimeoutException catch (e) {
        lastError = e;
      } on SocketException catch (e) {
        lastError = e;
      } on HttpException catch (e) {
        lastError = e;
      } on http.ClientException catch (e) {
        lastError = e;
      }
      if (attempt < retries) {
        await Future<void>.delayed(Duration(milliseconds: 300 * (attempt + 1)));
      }
    }
    throw lastError ?? const HttpException('Network request failed');
  }

  Future<dynamic> getJson(
    Uri uri, {
    Map<String, String>? headers,
    Duration timeout = defaultTimeout,
    int retries = 1,
  }) async {
    final res = await get(uri, headers: headers, timeout: timeout, retries: retries);
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('HTTP ${res.statusCode} for $uri');
    }
    return json.decode(res.body);
  }

  static bool _isTransientStatus(int code) =>
      code == 408 || code == 429 || code == 500 || code == 502 || code == 503 || code == 504;

  void close() => _client.close();
}
