import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:http/http.dart' as http;

/// Extracts a usable tint colour from artwork and caches it.
///
/// The image is decoded at 24px wide, every pixel is weighted by
/// saturation × value, and the hue is bucketed into 12 bins so a mostly-black
/// poster still yields the colour of its subject. Results live in a small LRU
/// keyed by URL, and in-flight requests are shared, so a hero that rebuilds
/// never downloads or decodes the same image twice.
abstract final class DominantColor {
  static const int _maxEntries = 192;
  static final LinkedHashMap<String, Color> _cache = LinkedHashMap<String, Color>();
  static final Map<String, Future<Color?>> _inflight = {};

  /// Cached tint for [url], or null when the image cannot be read.
  static Future<Color?> of(String url) {
    if (!url.startsWith('http')) return Future<Color?>.value();
    final hit = _cache.remove(url);
    if (hit != null) {
      _cache[url] = hit; // refresh LRU position
      return Future<Color?>.value(hit);
    }
    return _inflight.putIfAbsent(url, () async {
      try {
        final color = await _compute(url);
        if (color != null) {
          _cache[url] = color;
          while (_cache.length > _maxEntries) {
            _cache.remove(_cache.keys.first);
          }
        }
        return color;
      } catch (_) {
        return null;
      } finally {
        _inflight.remove(url);
      }
    });
  }

  /// Number of cached entries (tests and diagnostics).
  static int get cacheSize => _cache.length;

  static void clear() {
    _cache.clear();
    _inflight.clear();
  }

  static Future<Color?> _compute(String url) async {
    final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 15));
    if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
    final codec = await ui.instantiateImageCodec(response.bodyBytes, targetWidth: 24);
    final frame = await codec.getNextFrame();
    final image = frame.image;
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (data == null) return null;
      return _bucket(data.buffer.asUint8List(), image.width, image.height);
    } finally {
      image.dispose();
      codec.dispose();
    }
  }

  /// Picks the hue bin with the most saturation-weighted pixels and returns a
  /// mid-lightness version of it, so the tint works as a button fill.
  static Color? _bucket(List<int> rgba, int width, int height) {
    final weights = List<double>.filled(12, 0);
    final count = width * height;
    for (var i = 0; i < count; i++) {
      final o = i * 4;
      if (rgba[o + 3] < 128) continue;
      final hsl = HSLColor.fromColor(Color.fromARGB(255, rgba[o], rgba[o + 1], rgba[o + 2]));
      // Ignore near-black and near-white pixels: they carry no hue.
      if (hsl.lightness < .12 || hsl.lightness > .92) continue;
      final weight = hsl.saturation * (1 - (hsl.lightness - .5).abs() * 1.4);
      if (weight <= 0) continue;
      weights[(hsl.hue / 30).floor() % 12] += weight;
    }
    var best = 0;
    for (var i = 1; i < weights.length; i++) {
      if (weights[i] > weights[best]) best = i;
    }
    if (weights[best] <= 0) return null;
    return HSLColor.fromAHSL(1, best * 30.0 + 15, .58, .56).toColor();
  }
}
