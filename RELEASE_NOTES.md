# Streamix v1.0.2 (280)

Fix release for playback, ads, shorts performance, and desktop polish. Android + Windows.

## What changed

- Fixed YouTube playback failing from Home/Search/Channel (fresh manifest retry + muxed/HLS fallback, no empty-result dead end).
- Channel avatar letter no longer renders over the channel image (foreground-image avatar fix) across Home, Search and Shorts.
- Pre-roll video ad on every normal video play (all profiles). No ads in Shorts. 15s ad; click or ad end opens the advertiser site.
- Launch ad limited to once per day. Removed 15-minute interval and profile-switch ads.
- Ad loading hardened: 4 VAST attempts, click-through parsing, cached creative fallback, 12s watchdog.
- Shorts are shown in a 9:16 window and preload further ahead (smoother YouTube/Adult shorts scrolling).
- Adult home hero row is mixed across categories so it no longer duplicates a single row.
- Removed per-card channel avatar lookup storm (avatars resolved in batched search results) to reduce UI lag.
- YouTube stream options show Auto (HLS) + muxed qualities; source failover kept for seek/play errors.

## Artifacts

- `Streamix-flutter-latest.apk` - signed Android APK (62.7 MB), package `com.streamix.app`
- `dist/Streamix-flutter-latest.apk` - same signed APK in repo
- Windows installer: `StreamixSetup.exe` (native NSIS) in the PC repo
- Windows portable: `Streamix-windows-latest.zip` in the PC repo

## Versions / tags

- App version: **v1.0.2** (build 280)
- Main repo tag: `v1.0.2-flutter`
- PC repo tag: `v1.0.2-pc`

## Notes

- Android signing key unchanged (updates existing install).
- Update prompt checks GitHub releases; users on v1.0.1 will see the v1.0.2 update prompt.
- Ad fill depends on the ExoClick network; when no fill is returned the app falls back to the last working creative or a short dismissible fallback.
