# Streamix v1.0.3 (281)

Android TV support + v1.0.2 fixes packaged as the latest release.

## What changed

- Android TV support: added Leanback launcher entry, TV banner reference, and declared touchscreen not required (same APK works on Android phones/tablets and Android TV).
- Includes all v1.0.2 fixes: YouTube playback fix, channel avatar overlay fix, 9:16 shorts window, faster shorts preload, adult row de-dup, reduced lag, once-per-day launch ad, pre-roll video ad with click/end redirect (no ads in Shorts).

## Artifacts

- `Streamix-flutter-latest.apk` - signed Android/Android TV APK (universal)
- `Streamix-androidtv-latest.apk` - same signed APK labeled for Android TV
- `dist/Streamix-flutter-latest.apk` - same signed APK in repo

## Version / tags

- App version: **v1.0.3** (build 281)
- Main repo tag: `v1.0.3-flutter`
- PC repo tag: `v1.0.2-pc` (no Windows code change in this release)

## Notes

- Package: `com.streamix.app` (same signing key, updates existing install).
- Ad fill depends on ExoClick network availability.
