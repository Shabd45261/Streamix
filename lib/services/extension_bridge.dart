import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

/// Thrown when the desktop extension runtime cannot be started or a call into
/// the runtime fails. Callers treat it like any other provider failure.
class ExtensionHostException implements Exception {
  final String message;
  const ExtensionHostException(this.message);
  @override
  String toString() => message;
}

/// Transport for the CloudStream extension runtime. Android goes through the
/// `streamix/extensions` MethodChannel; Windows starts a child JVM running
/// `streamix-exthost.jar` and speaks newline-delimited JSON over stdio.
abstract class ExtensionBridge {
  Future<T?> invoke<T>(String method, [Map<String, dynamic>? args]);
  Future<void> dispose();
}

/// Android (and any platform without a bundled runtime): the Kotlin
/// ExtensionHost exposed as a MethodChannel.
class ChannelExtensionBridge implements ExtensionBridge {
  static const _channel = MethodChannel('streamix/extensions');
  const ChannelExtensionBridge();

  @override
  Future<T?> invoke<T>(String method, [Map<String, dynamic>? args]) =>
      _channel.invokeMethod<T>(method, args);

  @override
  Future<void> dispose() async {}
}

/// Windows: a child process running `desktop_ext_host`'s fat jar. Protocol:
/// one JSON object per line on stdin/stdout; a `{"ready":true}` frame when the
/// JVM is up and `{"id":...,"ok":true,"result":...}` / `{"id":...,"ok":false,
/// "error":"..."}` per request. Logs go to stderr.
class DesktopExtensionBridge implements ExtensionBridge {
  DesktopExtensionBridge({this.jarPath, this.javaPath});

  final String? jarPath;
  final String? javaPath;

  static const jarName = 'streamix-exthost.jar';

  Process? _process;
  Future<void>? _starting;
  int _nextId = 1;
  final Map<int, Completer<dynamic>> _pending = {};
  final List<String> _stderrTail = [];
  final List<VoidCallback> _exitListeners = [];
  bool _disposed = false;
  String _lastJar = '';
  String _lastJava = '';
  String _protocolVersion = '';

  /// Human-readable runtime details for the diagnostics export.
  String get diagnostics {
    final tail = _stderrTail.isEmpty ? '(no runtime log yet)' : _stderrTail.join('\n');
    return 'jar: ${_lastJar.isEmpty ? '(not started)' : _lastJar}\n'
        'java: ${_lastJava.isEmpty ? '(not started)' : _lastJava}\n'
        'protocol: ${_protocolVersion.isEmpty ? '(unknown)' : _protocolVersion}\n'
        'runtime log tail:\n$tail';
  }

  /// Last lines the child JVM wrote to stderr (for the diagnostics export).
  List<String> get stderrTail => List.unmodifiable(_stderrTail);

  /// Called whenever the child JVM exits unexpectedly (crash, OOM kill, …).
  /// The registry uses this to drop its stale "loaded" bookkeeping and reload.
  void addExitListener(VoidCallback listener) => _exitListeners.add(listener);

  /// Where the jar ships in the release folder: next to `streamix.exe` in an
  /// `exthost` subfolder. During development the Gradle build output is used
  /// as a fallback so `flutter run -d windows` works without a copy step.
  /// Candidate jar paths in priority order. Exposed for tests.
  @visibleForTesting
  static List<String> jarCandidates({
    String? exeDir,
    String? cwd,
    Map<String, String>? env,
  }) {
    final sep = Platform.pathSeparator;
    final environment = env ?? Platform.environment;
    final exe = exeDir ?? File(Platform.resolvedExecutable).parent.path;
    final current = cwd ?? Directory.current.path;
    return <String>[
      if (environment['STREAMIX_EXTHOST_JAR'] case final v? when v.isNotEmpty) v,
      '$exe${sep}exthost$sep$jarName',
      '$exe$sep$jarName',
      '$current${sep}exthost${sep}$jarName',
      '$current${sep}desktop_ext_host${sep}build${sep}dist${sep}$jarName',
      // `flutter run` puts the built exe under build/windows/x64/runner/Debug
      // or Release; walk up to the project root for the dev output.
      '$current$sep..$sep' 'desktop_ext_host${sep}build${sep}dist$sep$jarName',
    ];
  }

  static Future<String?> locateJar({
    @visibleForTesting String? exeDir,
    @visibleForTesting String? cwd,
    @visibleForTesting Map<String, String>? env,
  }) async {
    for (final path in jarCandidates(exeDir: exeDir, cwd: cwd, env: env)) {
      if (File(path).existsSync()) return File(path).absolute.path;
    }
    return null;
  }

  /// A bundled `jlink` runtime (shipped under exthost/runtime) always wins so
  /// end users do not need Java installed. JAVA_HOME and PATH are fallbacks
  /// for development machines.
  /// Candidate Java paths in priority order. Exposed for tests.
  @visibleForTesting
  static List<String> javaCandidates({
    String? exeDir,
    String? cwd,
    Map<String, String>? env,
    String? exeName,
  }) {
    final sep = Platform.pathSeparator;
    final environment = env ?? Platform.environment;
    final exe = exeDir ?? File(Platform.resolvedExecutable).parent.path;
    final current = cwd ?? Directory.current.path;
    final java = exeName ?? (Platform.isWindows ? 'java.exe' : 'java');
    return <String>[
      if (environment['STREAMIX_JAVA_EXE'] case final v? when v.isNotEmpty) v,
      '$exe${sep}exthost${sep}runtime${sep}bin$sep$java',
      '$current${sep}exthost${sep}runtime${sep}bin$sep$java',
      '$current${sep}desktop_ext_host${sep}runtime${sep}bin$sep$java',
      if (environment['JAVA_HOME'] case final home? when home.isNotEmpty) '$home${sep}bin$sep$java',
    ];
  }

  static Future<String?> locateJava({
    @visibleForTesting String? exeDir,
    @visibleForTesting String? cwd,
    @visibleForTesting Map<String, String>? env,
    @visibleForTesting String? exeName,
    @visibleForTesting bool probePath = true,
  }) async {
    for (final path in javaCandidates(exeDir: exeDir, cwd: cwd, env: env, exeName: exeName)) {
      if (File(path).existsSync()) return path;
    }
    if (!probePath) return null;
    // Last resort: `java` from PATH.
    try {
      final probe = await Process.run(
        Platform.isWindows ? 'where' : 'which',
        [Platform.isWindows ? 'java' : 'java'],
      );
      if (probe.exitCode == 0) {
        final first = (probe.stdout as String)
            .split(RegExp(r'\r?\n'))
            .map((e) => e.trim())
            .firstWhere((e) => e.isNotEmpty, orElse: () => '');
        if (first.isNotEmpty) return first;
      }
    } catch (_) {}
    return null;
  }

  Future<void> _ensureStarted() async {
    if (_disposed) {
      throw const ExtensionHostException('Extension runtime was shut down.');
    }
    // Always await an in-flight start: concurrent invoke() calls must not
    // write to stdin before the JVM has completed the ready handshake.
    final existing = _starting;
    if (existing != null) {
      await existing;
      return;
    }
    if (_process != null) return;
    final future = _start();
    _starting = future;
    try {
      await future;
    } finally {
      if (identical(_starting, future)) _starting = null;
    }
  }

  /// Writes one request frame and waits for its reply. Used by the startup
  /// handshake before `_starting` is cleared.
  Future<dynamic> _request(int id, String method, Map<String, dynamic> args, Duration timeout) async {
    final process = _process;
    if (process == null) throw const ExtensionHostException('The extension runtime is not running.');
    final completer = Completer<dynamic>();
    _pending[id] = completer;
    try {
      process.stdin.writeln(jsonEncode({'id': id, 'method': method, 'params': args}));
    } catch (e) {
      _pending.remove(id);
      throw ExtensionHostException('Could not reach the extension runtime: $e');
    }
    try {
      return await completer.future.timeout(timeout);
    } on TimeoutException {
      _pending.remove(id);
      throw ExtensionHostException('The extension runtime did not answer $method in time.');
    }
  }

  Future<void> _start() async {
    final jar = jarPath ?? await locateJar();
    if (jar == null || !File(jar).existsSync()) {
      throw const ExtensionHostException(
        'The extension runtime (streamix-exthost.jar) is missing from this install. '
        'Reinstall Streamix or run the desktop extension host build.',
      );
    }
    final java = javaPath ?? await locateJava();
    if (java == null) {
      throw const ExtensionHostException(
        'No Java runtime found for the extension host. Reinstall Streamix so its bundled runtime is restored.',
      );
    }
    final support = await getApplicationSupportDirectory();
    final work = Directory('${support.path}${Platform.pathSeparator}exthost');
    if (!await work.exists()) await work.create(recursive: true);

    final Process process;
    try {
      process = await Process.start(
        java,
        [
          '-Xmx768m',
          '-Dfile.encoding=UTF-8',
          '-Djava.awt.headless=true',
          '-Dstreamix.workdir=${work.path}',
          '-jar',
          jar,
          work.path,
        ],
        runInShell: false,
      );
    } catch (e) {
      throw ExtensionHostException('Could not start the extension runtime: $e');
    }
    _process = process;
    _stderrTail.clear();
    _lastJar = jar;
    _lastJava = java;
    _protocolVersion = '';

    final ready = Completer<void>();
    process.stdout
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      (line) {
        if (line.trim().isEmpty) return;
        if (line.length > 2 * 1024 * 1024) {
          debugPrint('[exthost] dropping oversized frame (${line.length} chars)');
          return;
        }
        Map<String, dynamic> frame;
        try {
          final decoded = jsonDecode(line);
          if (decoded is! Map) return;
          frame = Map<String, dynamic>.from(decoded);
        } catch (_) {
          debugPrint('[exthost] non-JSON frame: ${line.length > 200 ? '${line.substring(0, 200)}...' : line}');
          return;
        }
        if (frame['ready'] == true) {
          if (!ready.isCompleted) {
            _protocolVersion = (frame['version'] ?? '').toString();
            ready.complete();
          }
          debugPrint('[exthost] runtime ready: $_protocolVersion');
          return;
        }
        final id = frame['id'];
        final requestId = id is int ? id : int.tryParse('$id');
        if (requestId == null) return;
        final completer = _pending.remove(requestId);
        if (completer == null || completer.isCompleted) return;
        if (frame['ok'] == true) {
          completer.complete(frame['result']);
        } else {
          completer.completeError(
            ExtensionHostException((frame['error'] ?? 'Extension call failed').toString()),
          );
        }
      },
      onError: (Object e) {
        debugPrint('[exthost] stdout error: $e');
      },
      cancelOnError: false,
    );
    process.stderr
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
      (line) {
        // Keep a short tail so a crash can be explained to the user.
        if (line.trim().isEmpty) return;
        _stderrTail.add(line);
        if (_stderrTail.length > 40) _stderrTail.removeAt(0);
        debugPrint('[exthost] $line');
      },
      onError: (_) {},
    );
    unawaited(process.exitCode.then((code) => _onExit(process, code, ready)));

    try {
      await ready.future.timeout(const Duration(seconds: 25));
      // Validate the host protocol version and confirm the request loop is
      // alive before any caller writes real work to it.
      final major = _protocolVersion.split('.').first;
      if (major.isNotEmpty && major != '1') {
        throw ExtensionHostException(
          'The extension runtime speaks an unsupported protocol ($_protocolVersion). '
          'Reinstall Streamix to update it.',
        );
      }
      final pong = await _request(_nextId++, 'ping', const <String, dynamic>{}, const Duration(seconds: 15));
      if (pong is! Map || pong['ok'] != true) {
        throw const ExtensionHostException('The extension runtime failed its startup health check.');
      }
    } catch (e) {
      _kill(process);
      if (identical(_process, process)) _process = null;
      if (e is ExtensionHostException) rethrow;
      throw ExtensionHostException(
        'The extension runtime did not start (${e is TimeoutException ? 'timed out' : e}).${_stderrSummary()}',
      );
    }
  }

  String _stderrSummary() {
    if (_stderrTail.isEmpty) return '';
    final tail = _stderrTail.skip(_stderrTail.length > 3 ? _stderrTail.length - 3 : 0).join(' | ');
    return ' ($tail)';
  }

  void _onExit(Process process, int code, Completer<void> ready) {
    if (!identical(_process, process)) return;
    _process = null;
    final detail = _stderrSummary();
    final error = ExtensionHostException('The extension runtime stopped (exit $code).$detail');
    if (!ready.isCompleted) ready.completeError(error);
    for (final completer in _pending.values) {
      if (!completer.isCompleted) completer.completeError(error);
    }
    _pending.clear();
    debugPrint('[exthost] exited with $code$detail');
    if (!_disposed) {
      for (final listener in List<VoidCallback>.of(_exitListeners)) {
        try {
          listener();
        } catch (e) {
          debugPrint('[exthost] exit listener failed: $e');
        }
      }
    }
  }

  void _kill(Process process) {
    try {
      process.kill();
    } catch (_) {}
  }

  @override
  Future<T?> invoke<T>(String method, [Map<String, dynamic>? args]) async {
    await _ensureStarted();
    final process = _process;
    if (process == null) {
      throw const ExtensionHostException('The extension runtime is not running.');
    }
    // The host enforces its own 60-120 s provider timeouts; this only guards
    // against a wedged process.
    final timeout = method == 'loadLinks' || method == 'load' || method == 'getHome' || method == 'search'
        ? const Duration(seconds: 180)
        : const Duration(seconds: 90);
    final dynamic result = await _request(_nextId++, method, args ?? const <String, dynamic>{}, timeout);
    if (result == null) return null;
    if (result is T) return result;
    if (result is Map) return Map<String, dynamic>.from(result) as T;
    if (result is List) return List<dynamic>.from(result) as T;
    throw ExtensionHostException('Unexpected $method result: ${result.runtimeType}');
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final process = _process;
    _process = null;
    if (process == null) return;
    try {
      process.stdin.writeln(jsonEncode({'id': 0, 'method': 'shutdown', 'params': <String, dynamic>{}}));
      await process.stdin.flush();
    } catch (_) {}
    try {
      await process.exitCode.timeout(const Duration(seconds: 3));
    } on TimeoutException {
      _kill(process);
    }
  }
}
