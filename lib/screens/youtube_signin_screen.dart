import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/browser_signin.dart';
import '../services/system_channel.dart';
import '../services/youtube_auth.dart';
import '../theme.dart';

/// Google's own sign-in page. On Android it runs in an in-app browser and the
/// youtube.com cookies are taken over when the page lands back on YouTube. On
/// desktop the app opens the system browser on a temporary profile and reads
/// the session cookies over the local DevTools socket, with manual pasting as
/// a fallback. Either way the app never sees the password.
class YoutubeSignInScreen extends StatefulWidget {
  const YoutubeSignInScreen({super.key});

  @override
  State<YoutubeSignInScreen> createState() => _YoutubeSignInScreenState();
}

class _YoutubeSignInScreenState extends State<YoutubeSignInScreen> {
  WebViewController? _web;
  bool _saving = false;
  bool _loading = true;
  bool _capturing = false;
  int _progress = 0;
  String? _error;
  final _cookieField = TextEditingController();

  static const _signInUrl = 'https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&hl=en'
      '&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Dm%26hl%3Den%26next%3D%252F';

  bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (_isAndroid) _start();
  }

  @override
  void dispose() {
    _cookieField.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      // Google refuses sign-in from a UA that announces an embedded WebView
      // ("; wv"); this is the same engine without the marker.
      final defaultUa = await SystemChannel.webViewUserAgent();
      final ua = (defaultUa ?? 'Mozilla/5.0 (Linux; Android 13) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36')
          .replaceAll('; wv', '');
      if (!mounted) return;
      final web = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(AppColors.bg)
        ..setUserAgent(ua)
        ..setNavigationDelegate(NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (url) {
            if (mounted) setState(() => _loading = false);
            _onPage(url);
          },
          onWebResourceError: (e) {
            if (!mounted || e.isForMainFrame == false) return;
            setState(() {
              _loading = false;
              _error = 'Could not open the sign-in page (${e.description}). Check the connection and try again.';
            });
          },
        ))
        ..loadRequest(Uri.parse(_signInUrl));
      setState(() => _web = web);
    } catch (e) {
      setState(() {
        _loading = false;
        _error = 'The in-app browser is not available on this device. $e';
      });
    }
  }

  static bool _looksSignedIn(String cookie) {
    final hasSid = cookie.contains('SID=') || cookie.contains('__Secure-1PSID=');
    final hasAuth = cookie.contains('SAPISID=') || cookie.contains('__Secure-3PAPISID=');
    return hasSid && hasAuth;
  }

  Future<void> _onPage(String url) async {
    if (_saving || !mounted) return;
    if (!url.contains('youtube.com')) return;
    final cookie = await SystemChannel.getCookie('https://www.youtube.com');
    if (cookie == null || !_looksSignedIn(cookie)) return;
    _saving = true;
    setState(() {});
    try {
      await YoutubeAuth.instance.signIn(cookie);
      await SystemChannel.clearCookies();
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save the session. Try again.';
        });
      }
    }
  }

  Future<void> _openBrowser() async {
    final opened = await launchUrl(Uri.parse(_signInUrl), mode: LaunchMode.externalApplication);
    if (!opened && mounted) setState(() => _error = 'Could not open the browser.');
  }

  /// Desktop: the browser signs in on a temporary profile and the app reads
  /// the cookies itself over the local DevTools socket.
  Future<void> _captureFromBrowser() async {
    setState(() {
      _capturing = true;
      _error = null;
    });
    try {
      final cookie = await BrowserSignin.captureYoutubeCookies();
      if (!mounted) return;
      if (cookie == null) {
        setState(() {
          _capturing = false;
          _error = 'Sign-in was not completed. You can try again or paste the cookie header below.';
        });
        return;
      }
      await YoutubeAuth.instance.signIn(cookie);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _capturing = false;
        _error = 'Could not read the browser session. Try the manual paste below.';
      });
    }
  }

  Future<void> _savePastedCookie() async {
    final cookie = _cookieField.text.trim().replaceAll(RegExp(r'[\r\n]+'), ' ');
    if (cookie.isEmpty) return;
    if (!_looksSignedIn(cookie)) {
      setState(() => _error = 'That is not a signed-in YouTube cookie. Copy the full cookie header from a youtube.com request.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await YoutubeAuth.instance.signIn(cookie);
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = 'Could not save the session. Try again.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('Sign in to YouTube'),
        leading: IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => Navigator.of(context).maybePop()),
        actions: [
          if (YoutubeAuth.instance.signedIn)
            TextButton(
              onPressed: () async {
                await YoutubeAuth.instance.signOut();
                await SystemChannel.clearCookies();
                if (context.mounted) Navigator.of(context).pop(false);
              },
              child: const Text('Sign out'),
            ),
        ],
      ),
      body: !_isAndroid
          ? _desktopBody(scheme)
          : Stack(
              children: [
                if (_web != null) WebViewWidget(controller: _web!),
                if (_loading || _saving)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    child: Column(children: [
                      LinearProgressIndicator(value: _progress > 0 && _progress < 100 ? _progress / 100 : null),
                      const Padding(
                        padding: EdgeInsets.only(top: 10),
                        child: Text('Loading Google sign-in…', style: TextStyle(fontSize: 12, color: AppColors.muted)),
                      ),
                    ]),
                  ),
                if (_error != null)
                  ColoredBox(
                    color: scheme.surface,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(mainAxisSize: MainAxisSize.min, children: [
                          const Icon(Icons.error_outline_rounded, size: 40),
                          const SizedBox(height: 12),
                          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted)),
                          const SizedBox(height: 16),
                          FilledButton(onPressed: _start, child: const Text('Try again')),
                        ]),
                      ),
                    ),
                  ),
                if (_saving)
                  ColoredBox(
                    color: scheme.surface,
                    child: const Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        CircularProgressIndicator(),
                        SizedBox(height: 16),
                        Text('Finishing sign-in…', style: TextStyle(fontWeight: FontWeight.w700)),
                      ]),
                    ),
                  ),
              ],
            ),
    );
  }

  /// Desktop sign-in: the browser does the login, the user hands back the
  /// cookie header, and the rest of the app uses it exactly like Android's.
  Widget _desktopBody(ColorScheme scheme) {
    final muted = TextStyle(color: scheme.onSurfaceVariant, fontSize: 13, height: 1.45);
    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 40),
      children: [
        Icon(Icons.account_circle_outlined, size: 56, color: scheme.primary),
        const SizedBox(height: 12),
        const Text('Sign in on PC', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w900)),
        const SizedBox(height: 6),
        Text(
          'Streamix opens your browser on a temporary profile for the sign-in, then picks up the session automatically. Your normal browser profile is not touched.',
          style: muted,
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          onPressed: _capturing ? null : _captureFromBrowser,
          icon: _capturing
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.catching_pokemon_rounded),
          label: Text(_capturing ? 'Waiting for sign-in…' : 'Sign in automatically'),
        ),
        const SizedBox(height: 10),
        OutlinedButton.icon(
          onPressed: _openBrowser,
          icon: const Icon(Icons.open_in_new_rounded),
          label: const Text('Open YouTube sign-in in my browser'),
        ),
        const SizedBox(height: 24),
        Text('Or paste the cookie header yourself:', style: muted.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        const _Step(number: 1, text: 'Sign in to YouTube in the browser that just opened.'),
        const _Step(number: 2, text: 'Press F12, open Network, reload youtube.com and copy the cookie request header of any request.'),
        const _Step(number: 3, text: 'Paste it below and save.'),
        const SizedBox(height: 16),
        TextField(
          controller: _cookieField,
          minLines: 3,
          maxLines: 5,
          style: const TextStyle(fontSize: 12),
          decoration: const InputDecoration(
            labelText: 'YouTube cookie header',
            hintText: 'SID=...; HSID=...; SAPISID=...',
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: _saving ? null : _savePastedCookie,
          icon: _saving
              ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.login_rounded),
          label: Text(_saving ? 'Saving…' : 'Save session'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 14),
          Text(_error!, style: TextStyle(color: scheme.error, fontSize: 12.5)),
        ],
      ],
    );
  }
}

/// One numbered instruction in the desktop sign-in flow.
class _Step extends StatelessWidget {
  final int number;
  final String text;
  const _Step({required this.number, required this.text});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
          child: Text('$number', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: scheme.onPrimaryContainer)),
        ),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12.5, height: 1.4))),
      ]),
    );
  }
}
