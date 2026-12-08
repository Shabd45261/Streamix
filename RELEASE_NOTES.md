# Streamix v1.0.4 (282)

Android TV usability fixes + performance fix for YouTube profile.

## What changed

- Fixed Android TV D-pad navigation issues: profile switcher/cards/select actions respond to D-pad Select/Enter, search and channel items are focusable, settings/PIN screens tuned for TV navigation.
- Fixed back behavior: Android/TV back navigates back (or returns Home) instead of closing the app unexpectedly.
- Fixed player exit orientation issue: leaving a video no longer forces the app into portrait/9:16 on TV.
- Fixed TV launcher/home-screen entry: split phone/TV launcher intent filters and added TV banner.
- Fixed YouTube profile freeze/lag: YouTube home/shorts loading is batched, reduced, and timeout-guarded to avoid overloading TV/low-end devices.
- Updated stale settings/about text.

## Artifacts

- `Streamix-flutter-latest.apk` - signed universal Android/Android TV APK
- `Streamix-androidtv-latest.apk` - same signed APK labeled for Android TV
- `dist/Streamix-flutter-latest.apk`
- `dist/Streamix-androidtv-latest.apk`

## Version / tags

- App version: **v1.0.4** (build 282)
- Main repo tag: `v1.0.4-flutter`
- PC repo tag: `v1.0.2-pc` (no Windows code change)

## Notes

- Package: `com.streamix.app` (same signing key, updates existing install).
- Ad fill/click URL availability depends on ExoClick/VAST response.
