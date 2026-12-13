import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Captures YouTube cookies automatically on desktop.
///
/// Desktop has no in-app WebView, so sign-in used to mean copying the cookie
/// header out of the browser by hand. Instead the app starts the user's
/// Chromium-based browser on a throw-away profile with the DevTools protocol
/// enabled, lets the user sign in on Google's own page, and reads the cookies
/// over the local debugging socket once the session appears. The user's normal
/// browser profile is never touched, and the temporary one is deleted
/// afterwards.
class BrowserSignin {
  /// Cookies that only exist once a real session is established.
  static const _authNames = [
    'SID',
    'HSID',
    'SSID',
    'APISID',
    'SAPISID',
    '__Secure-1PSID',
    '__Secure-3PSID',
  ];

  /// Opens the browser and waits for the user to finish signing in.
  /// Returns the cookie header, or null when the flow was cancelled or timed
  /// out. The caller stores the header with `YoutubeAuth.signIn`.
  static Future<String?> captureYoutubeCookies({
    Duration timeout = const Duration(minutes: 5),
  }) async {
    if (!(Platform.isWindows || Platform.isMacOS || Platform.isLinux)) {
      return null;
    }
    final exe = findBrowser();
    if (exe == null) return null;
    final profile = await Directory.systemTemp.createTemp('streamix_signin_');
    final port = await _freePort();
    Process? proc;
    try {
      proc = await Process.start(exe, [
        '--user-data-dir=${profile.path}',
        '--remote-debugging-port=$port',
        '--no-first-run',
        '--no-default-browser-check',
        'https://www.youtube.com/signin',
      ]);
      proc.stdout.drain<void>();
      proc.stderr.drain<void>();
      var exited = false;
      proc.exitCode.then((_) => exited = true);
      final deadline = DateTime.now().add(timeout);
      String? wsUrl;
      while (!exited && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(seconds: 2));
        wsUrl ??= await _pageSocket(port);
        if (wsUrl == null) continue;
        final cookies = await _cookies(wsUrl);
        if (cookies == null) {
          // The page target was replaced (redirect during sign-in).
          wsUrl = null;
          continue;
        }
        final header = _header(cookies);
        if (header != null) return header;
      }
      return null;
    } finally {
      proc?.kill();
      try {
        await profile.delete(recursive: true);
      } catch (_) {}
    }
  }

  /// First Chromium-based browser found on this machine.
  static String? findBrowser() {
    final env = Platform.environment;
    final programFiles = env['PROGRAMFILES'] ?? r'C:\Program Files';
    final programFilesX86 = env['PROGRAMFILES(X86)'] ?? r'C:\Program Files (x86)';
    final localAppData = env['LOCALAPPDATA'] ?? '';
    final candidates = <String>[
      if (Platform.isWindows) ...[
        '$programFiles\\Google\\Chrome\\Application\\chrome.exe',
        '$programFilesX86\\Google\\Chrome\\Application\\chrome.exe',
        if (localAppData.isNotEmpty) '$localAppData\\Google\\Chrome\\Application\\chrome.exe',
        '$programFiles\\Microsoft\\Edge\\Application\\msedge.exe',
        '$programFilesX86\\Microsoft\\Edge\\Application\\msedge.exe',
        '$programFiles\\BraveSoftware\\Brave-Browser\\Application\\brave.exe',
        '$programFilesX86\\BraveSoftware\\Brave-Browser\\Application\\brave.exe',
      ],
      if (Platform.isMacOS) ...[
        '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome',
        '/Applications/Microsoft Edge.app/Contents/MacOS/Microsoft Edge',
        '/Applications/Brave Browser.app/Contents/MacOS/Brave Browser',
      ],
      if (Platform.isLinux) ...[
        '/usr/bin/google-chrome',
        '/usr/bin/chromium',
        '/usr/bin/chromium-browser',
        '/usr/bin/microsoft-edge',
      ],
    ];
    for (final path in candidates) {
      if (path.trim().isEmpty) continue;
      if (File(path).existsSync()) return path;
    }
    return null;
  }

  static Future<int> _freePort() async {
    final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = socket.port;
    await socket.close();
    return port;
  }

  /// WebSocket URL of the first page target the browser exposes.
  static Future<String?> _pageSocket(int port) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 3);
    try {
      final req = await client.getUrl(Uri.parse('http://127.0.0.1:$port/json/list'));
      final res = await req.close().timeout(const Duration(seconds: 5));
      if (res.statusCode != 200) return null;
      final body = await res.transform(utf8.decoder).join();
      final list = jsonDecode(body);
      if (list is! List) return null;
      for (final entry in list.whereType<Map>()) {
        if ((entry['type'] ?? '') != 'page') continue;
        final ws = (entry['webSocketDebuggerUrl'] ?? '').toString();
        if (ws.startsWith('ws://')) return ws;
      }
      return null;
    } catch (_) {
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// All cookies of the browser profile via the DevTools protocol.
  static Future<List<Map>?> _cookies(String wsUrl) async {
    WebSocket? ws;
    try {
      ws = await WebSocket.connect(wsUrl).timeout(const Duration(seconds: 5));
      final done = Completer<List<Map>?>();
      ws.listen(
        (data) {
          try {
            final map = jsonDecode(data as String) as Map<String, dynamic>;
            if (map['id'] != 1) return;
            final cookies = map['result']?['cookies'];
            if (!done.isCompleted) {
              done.complete((cookies as List? ?? const []).whereType<Map>().map((e) => e.cast<String, dynamic>()).toList());
            }
          } catch (_) {}
        },
        onError: (_) {
          if (!done.isCompleted) done.complete(null);
        },
        onDone: () {
          if (!done.isCompleted) done.complete(null);
        },
      );
      ws.add(jsonEncode({'id': 1, 'method': 'Network.getAllCookies'}));
      return await done.future.timeout(const Duration(seconds: 10), onTimeout: () => null);
    } catch (_) {
      return null;
    } finally {
      await ws?.close();
    }
  }

  /// Builds the cookie header once the account cookies are present.
  static String? _header(List<Map> cookies) {
    final byName = <String, String>{};
    for (final c in cookies) {
      final domain = (c['domain'] ?? '').toString();
      if (!domain.endsWith('youtube.com') && !domain.endsWith('google.com')) {
        continue;
      }
      final name = (c['name'] ?? '').toString();
      final value = (c['value'] ?? '').toString();
      if (name.isEmpty || value.isEmpty) continue;
      byName[name] = value;
    }
    if (!_authNames.any(byName.containsKey)) return null;
    return byName.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }
}
