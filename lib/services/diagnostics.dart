import 'dart:collection';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../app_version.dart';
import 'extension_bridge.dart';
import 'extension_manager.dart';
import 'provider_registry.dart';

/// Lightweight in-app diagnostics: a ring buffer that mirrors every
/// [debugPrint] line (bridge traffic, provider errors, playback failures) plus
/// a report builder that bundles version, OS, extension runtime state and
/// resolved jar/java paths so bug reports can be answered without a debugger.
class Diagnostics {
  Diagnostics._();
  static final Diagnostics instance = Diagnostics._();

  static const int _maxLines = 300;
  final Queue<String> _lines = Queue<String>();
  DebugPrintCallback? _originalPrint;
  bool _installed = false;

  /// Starts capturing [debugPrint]. Safe to call more than once.
  void install() {
    if (_installed) return;
    _installed = true;
    _originalPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      _originalPrint?.call(message, wrapWidth: wrapWidth);
      if (message != null) log(message);
    };
  }

  /// Appends one or more lines (newlines split into separate entries).
  void log(String message) {
    final now = DateTime.now();
    final stamp = '${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:'
        '${now.second.toString().padLeft(2, '0')}';
    for (final line in message.split('\n')) {
      _lines.addLast('[$stamp] $line');
      while (_lines.length > _maxLines) {
        _lines.removeFirst();
      }
    }
  }

  /// Captured log lines, oldest first.
  List<String> get lines => List.unmodifiable(_lines);

  /// Builds the plain-text diagnostics report.
  Future<String> buildReport() async {
    final b = StringBuffer()
      ..writeln('Streamix diagnostics')
      ..writeln('generated: ${DateTime.now().toIso8601String()}')
      ..writeln('version: $kAppVersionLabel')
      ..writeln('os: ${Platform.operatingSystem} ${Platform.operatingSystemVersion}')
      ..writeln('debug build: $kDebugMode')
      ..writeln('executable: ${Platform.resolvedExecutable}');
    try {
      b
        ..writeln('')
        ..writeln('--- extension runtime ---')
        ..writeln(ProviderRegistry.instance.diagnostics());
    } catch (e) {
      b.writeln('provider registry: unavailable ($e)');
    }
    if (Platform.isWindows) {
      try {
        final jar = await DesktopExtensionBridge.locateJar();
        final java = await DesktopExtensionBridge.locateJava();
        b
          ..writeln('resolved jar: ${jar ?? '(not found)'}')
          ..writeln('resolved java: ${java ?? '(not found)'}');
      } catch (e) {
        b.writeln('jar/java lookup failed: $e');
      }
    }
    try {
      final m = ExtensionManager.instance;
      b
        ..writeln('')
        ..writeln('--- extensions ---')
        ..writeln('repositories: ${m.repos.length}')
        ..writeln('installed: ${m.installed.length} (${m.installed.where((e) => e.enabled).length} enabled)')
        ..writeln('runtime cache bytes: ${await m.runtimeCacheBytes()}');
      for (final e in m.installed) {
        b.writeln('  - ${e.name} ${e.version} [${e.enabled ? 'enabled' : 'disabled'}] ${e.path}');
      }
    } catch (e) {
      b.writeln('extensions: unavailable ($e)');
    }
    b
      ..writeln('')
      ..writeln('--- app log (last ${_lines.length} lines) ---')
      ..writeln(_lines.isEmpty ? '(no log lines captured)' : _lines.join('\n'));
    return b.toString();
  }

  /// Writes the report to `Documents/Streamix/streamix-diagnostics-*.txt`.
  Future<File> exportReport() async {
    final report = await buildReport();
    final base = await getApplicationDocumentsDirectory();
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final name = 'streamix-diagnostics-${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}.txt';
    final dir = Directory('${base.path}${Platform.pathSeparator}Streamix');
    if (!await dir.exists()) await dir.create(recursive: true);
    final file = File('${dir.path}${Platform.pathSeparator}$name');
    await file.writeAsString(report, flush: true);
    return file;
  }
}
