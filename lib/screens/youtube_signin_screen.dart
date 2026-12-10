import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../services/system_channel.dart';
import '../services/youtube_auth.dart';
import '../theme.dart';

/// Google's own sign-in page in an in-app browser. The app never sees the
/// password: once the page lands back on YouTube signed in, the youtube.com
/// cookies are taken over (encrypted at rest) and the browser's copy is
/// wiped.
class YoutubeSignInScreen extends StatefulWidget {
  const YoutubeSignInScreen({super.key});

  @override
  State<YoutubeSignInScreen> createState() => _YoutubeSignInScreenState();
}

class _YoutubeSignInScreenState extends State<YoutubeSignInScreen> {
  WebViewController? _web;
  bool _saving = false;
  String? _error;

  static const _ua = 'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';

  static const _signInUrl = 'https://accounts.google.com/ServiceLogin?service=youtube&uilel=3&passive=true&hl=en'
      '&continue=https%3A%2F%2Fwww.youtube.com%2Fsignin%3Faction_handle_signin%3Dtrue%26app%3Dm%26hl%3Den%26next%3D%252F';

  bool get _supported => defaultTargetPlatform == TargetPlatform.android;

  @override
  void initState() {
    super.initState();
    if (!_supported) return;
    _web = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.bg)
      ..setUserAgent(_ua)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: _onPage,
        onWebResourceError: (_) {},
      ))
      ..loadRequest(Uri.parse(_signInUrl));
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
      body: !_supported
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(32),
                child: Text(
                  'YouTube sign-in is available in the Android app. On desktop, use the app signed out.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted),
                ),
              ),
            )
          : Stack(
              children: [
                if (_web != null) WebViewWidget(controller: _web!),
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
                if (_error != null)
                  ColoredBox(
                    color: scheme.surface,
                    child: Center(
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        Text(_error!, textAlign: TextAlign.center),
                        const SizedBox(height: 12),
                        FilledButton(onPressed: () => setState(() => _error = null), child: const Text('Close')),
                      ]),
                    ),
                  ),
              ],
            ),
    );
  }
}
