# Streamix v1.0.5 (283)

Material 3 Expressive refresh + faster Shorts + YouTube sign-in.

## What changed

- New Material 3 Expressive look adapted from Su-Tube: lilac-on-ink palette, rounded heavy typography, 28 dp cards, pill controls, no tap ripple, floating capsule navigation bar.
- Floating capsule bottom nav (same style as Su-Tube): Home, Shorts, Search, Library, Settings. Shorts disappears in the Movies profile and the bar resizes. No Posts/Subscriptions tabs.
- Shorts disk bank (Su-Tube's ShortsBank idea): the next 10 unseen shorts are downloaded in ranged chunks to a persistent cache, so they start instantly even after reopening the app. Seen shorts are evicted. Applies to YouTube and adult shorts.
- YouTube account sign-in: in-app Google sign-in page, youtube.com session cookies taken over and kept encrypted, and used for YouTube requests, home recommendations and subscriptions. Sign out from the account button.
- YouTube player: Comments and Up next sheets added; series keep the full episode list in the Episodes sheet.
- Settings/About text updated; cached-ad and YouTube loading stability kept from v1.0.4.

## Artifacts

- `Streamix-flutter-latest.apk` - signed universal Android/Android TV APK
- `Streamix-androidtv-latest.apk` - same signed APK labeled for Android TV
- `dist/Streamix-flutter-latest.apk`
- `dist/Streamix-androidtv-latest.apk`
- Windows: `StreamixSetup.exe` + `Streamix-windows-latest.zip` in the PC repo

## Version / tags

- App version: **v1.0.5** (build 283)
- Main repo tag: `v1.0.5-flutter`
- PC repo tag: `v1.0.3-pc`

## Notes

- Package: `com.streamix.app` (same signing key, updates existing install).
- YouTube sign-in is available in the Android app (the desktop app runs signed out).
- Google can suspend accounts used with unofficial clients; a secondary account is safer.
