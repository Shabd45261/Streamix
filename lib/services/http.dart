import 'dart:convert';
import 'package:http/http.dart' as http;

const kUserAgent =
    'Mozilla/5.0 (Linux; Android 13; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

class Http {
  static Future<dynamic> getJson(String url, {Map<String, String>? headers, int timeout = 15}) async {
    final res = await http
        .get(Uri.parse(url), headers: {'Accept': 'application/json, text/plain, */*', 'User-Agent': kUserAgent, ...?headers})
        .timeout(Duration(seconds: timeout));
    if (res.statusCode < 200 || res.statusCode >= 300) throw Exception('HTTP ${res.statusCode} for $url');
    final body = res.body.trim();
    if (body.isEmpty) return null;
    return json.decode(body);
  }

  static Future<String> getText(String url, {Map<String, String>? headers, int timeout = 15}) async {
    final res = await http
        .get(Uri.parse(url), headers: {'User-Agent': kUserAgent, ...?headers})
        .timeout(Duration(seconds: timeout));
    if (res.statusCode < 200 || res.statusCode >= 300) throw Exception('HTTP ${res.statusCode} for $url');
    return res.body;
  }
}
