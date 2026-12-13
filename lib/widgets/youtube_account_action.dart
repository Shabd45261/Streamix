import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../screens/youtube_signin_screen.dart';
import '../services/youtube_auth.dart';
import 'primitives/app_sheet.dart';

/// Sign-in / account button for the shell header on the YouTube profile.
/// Extracted from the old home header: after the flow finishes the home feed
/// reloads itself by watching [YoutubeAuth], so this widget needs no
/// callback.
class YoutubeAccountAction extends StatelessWidget {
  const YoutubeAccountAction({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<YoutubeAuth>();
    final expired = auth.signedIn && auth.sessionExpired;
    return IconButton(
      tooltip: !auth.signedIn
          ? 'Sign in to YouTube'
          : expired
              ? 'YouTube session expired'
              : 'YouTube account',
      icon: Icon(
        !auth.signedIn
            ? Icons.account_circle_outlined
            : expired
                ? Icons.sync_problem_rounded
                : Icons.account_circle_rounded,
      ),
      onPressed: () async {
        if (!auth.signedIn) {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const YoutubeSignInScreen()));
          return;
        }
        final name = auth.accountName;
        final signedInAgain = await showAppSheet<bool>(
          context,
          builder: (sheetContext) => AppSheet(
            alignment: CrossAxisAlignment.center,
            children: [
              Icon(expired ? Icons.sync_problem_rounded : Icons.account_circle_rounded, size: 56),
              const SizedBox(height: 8),
              Text(
                name != null && name.isNotEmpty ? name : 'Signed in to YouTube',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              Text(
                expired
                    ? 'YouTube no longer accepts this session, so your subscriptions and recommendations are paused. Sign in again to restore them.'
                    : 'Recommendations, subscriptions and history use your account.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12.5),
              ),
              const SizedBox(height: 16),
              if (expired)
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.of(sheetContext).pop(true),
                  icon: const Icon(Icons.login_rounded),
                  label: const Text('Sign in again'),
                ),
              if (expired) const SizedBox(height: 8),
              FilledButton.tonalIcon(
                onPressed: () async {
                  Navigator.of(sheetContext).pop(false);
                  await auth.signOut();
                },
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Sign out'),
              ),
            ],
          ),
        );
        if (signedInAgain == true && context.mounted) {
          await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const YoutubeSignInScreen()));
        }
      },
    );
  }
}
