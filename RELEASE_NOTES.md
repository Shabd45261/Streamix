# Streamix v1.0.6 (284)

Navigation bar redesign, YouTube home caching and sign-in fixes.

## What changed

- Floating capsule nav redesigned to the reference: compact wrap-content pill, tonal surfaceContainerHighest fill, no outline/shadow, selected primaryContainer pill with icon + label, tight icon-only targets, press scale, icon crossfade/overshoot, spring sizing, haptic on real selection changes.
- Fixed wrong selected tab: the index was derived from a remembered profile that was null on first build / stale after a profile switch. Selected state is now the current page, so Search and Library highlight correctly.
- Bottom bar overlays content with a gradient scrim instead of a solid strip; Shorts stays readable over black.
- YouTube home now shows the last successful feed immediately (persisted cache) and refreshes in the background, instead of hanging on placeholders.
- Sign-in: uses the platform WebView user agent without the "; wv" marker, shows loading progress instead of a black screen, and surfaces page errors with a retry.

## Artifacts

- `Streamix-flutter-latest.apk` - signed universal Android/Android TV APK
- `Streamix-androidtv-latest.apk` - same signed APK labeled for Android TV
- `dist/Streamix-flutter-latest.apk`, `dist/Streamix-androidtv-latest.apk`
- Windows: `StreamixSetup.exe` + `Streamix-windows-latest.zip` in the PC repo

## Version / tags

- App version: **v1.0.6** (build 284)
- Main repo tag: `v1.0.6-flutter`
- PC repo tag: `v1.0.4-pc`

## Notes

- Package: `com.streamix.app` (same signing key, updates existing install).
- Google can suspend accounts used with unofficial clients; a secondary account is safer.
