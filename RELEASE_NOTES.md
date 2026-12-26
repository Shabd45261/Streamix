# Streamix 1.1.4

- **Tag:** `v1.1.4-flutter` (Flutter/Android repo) / `v1.1.4-pc` (Windows PC repo)
- **Build:** `1.1.4+289`
- **Date:** 2026-12-26
- **Platforms:** Android (phone / tablet / TV), Windows PC

## Description

Streamix 1.1.4 packages the post-1.1.3 UX/internal completion pass: playback
defaults and resume controls wired end to end, stronger backup/restore
(profiles plus playback/UI/provider prefs), extension-runtime hardening,
library bulk actions and episode progress markers, queue/mini-player controls,
and release/update polish.

## Highlights

- **Playback / player:** default speed, ask-before-resume, and seek step are now applied by the player session; mini-player shows progress/time and queue next/previous/up-next controls; queue is persisted/reorderable; subtitle offset/appearance controls persist.
- **Settings / storage:** Adult PIN set/change/remove/lock with salted PIN storage; per-profile clear actions; JSON backup export/import now includes profiles and playback/UI/provider prefs.
- **Library:** bulk select/move/delete actions for active library tabs; episode cards show watched/in-progress markers; media actions include open/copy/remove-from-continue/mark-finished.
- **Extensions/runtime:** desktop extension host restart backoff/frame-size guard; Kotlin host bounded request pool + oversized-frame guard + clean shutdown (rebuilt host jar); global crash capture to diagnostics.
- **Release/update:** Windows installer registers `cloudstreamrepo://`; update checks use shared HTTP helper with light retry and show checksum asset when available; CI/release workflow + release-check/version-bump scripts added.

## Downloads

| Platform | File | Size | SHA-256 |
| --- | --- | --- | --- |
| Android (phone / tablet / TV) | `Streamix-flutter-latest.apk` (`Streamix-androidtv-latest.apk` is the same file) | 84.4 MB | `3D6527DEF1F584B6D41E958ACDA8008A7286087E8779CD4BD6F166FD418EC289` |
| Windows PC (portable) | `Streamix-windows-latest.zip` | 85.4 MB | `7D1EA47CD64E92FB70F4740EE063220D084744F0599264A5C61CBD3E566A6E08` |
| Windows PC (installer) | `StreamixSetup.exe` | 73.3 MB | `43B256908E0D6669262C815BEE85A0F819543F09BBF8BBFCD392E895145EC502` |

## Upgrade Notes

- App/user data is kept on upgrade. The Windows installer asks before deleting
  `%APPDATA%\Streamix` on uninstall.
- Backups exported from 1.1.4 include playback/UI/provider prefs in addition to
  profiles/progress/library/history.
