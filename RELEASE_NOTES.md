# Streamix 1.1.3

- **Tag:** `v1.1.3-flutter` (Flutter/Android repo) / `v1.1.3-pc` (Windows PC repo)
- **Build:** `1.1.3+288`
- **Date:** 2026-12-26
- **Platforms:** Android (phone / tablet / TV), Windows PC

## Description

Streamix 1.1.3 is a completion pass over the five domain audits: extension
runtime robustness and diagnostics, a unified Library with collections and
Undo, a polished player (subtitles, audio state, next episode, hover), and
release/settings polish.

## Downloads

| Platform | File | Size | SHA-256 |
| --- | --- | --- | --- |
| Android (phone / tablet / TV) | `Streamix-flutter-latest.apk` (`Streamix-androidtv-latest.apk` is the same file) | 83.9 MB | `4216D11AEAD12C4944C11366B5FF93591E85E7CD1D2478569DC7228F343A42D4` |
| Windows PC (installer) | `StreamixSetup.exe` | 73.2 MB | `44EE2842FD9EF4515A3838B67939C00C88C4340E9A56E3B2CD223A00FCBFB00B` |
| Windows PC (portable) | `Streamix-windows-latest.zip` | 85.3 MB | `003FFB44194D1883618E3DE58C81F9313E485755B2C9DD845AF6A255560CDA5B` |

Versioned copies: `D:\Streamix\dist\v1.1.3\`. Android build: `versionCode 288`, `versionName 1.1.3`.

## What's new in 1.1.3

### CloudStream extensions
- Desktop host handshake now validates the protocol major version and runs a
  `ping` health check before any provider call; a crashed host is restarted
  and retried once.
- Jar/runtime discovery is testable and ordered: env override, bundled
  `exthost` folder next to the exe, then development build output; the bundled
  Java 17 runtime always wins over `JAVA_HOME`/PATH.
- Extension downloads verify MD5/SHA-256 checksums when the repository
  provides one, and repo status warnings (down, slow, beta, size mismatch)
  are shown after install.
- Settings -> Extensions: per-plugin spinners, active-provider selector per
  profile, runtime/plugin error list, and a runtime cache card that shows the
  unpacked-jar cache size and clears it without removing installed extensions.
- Home and Search fall back to the built-in feed when the active extension
  returns nothing, with a notice that names the provider and the real error.
  Search supports **Load more** pagination through `searchPage`.
- Detail/Player show the extension's actual failure (provider missing, load
  failed, no playable sources) with Retry instead of a generic message.
- Desktop host supports `plugin.resources` from the `.cs3` package; Android
  host fills poster fallback, trailer id and cast.

### Library
- One Library tab for every profile: All / Movies / Series filter, search,
  sort, counts, and badges on saved entries.
- Continue Watching card menu: remove from Continue Watching, mark finished,
  add to Library. History pause is per profile.
- Clear actions are undoable (history, progress, Library, Liked), and the
  Hidden titles & channels manager can restore anything hidden.
- Collections: create, rename, delete, reorder and remove entries; "Add to
  collection" is a checklist sheet; collection pages are reachable from the
  Library shelf and the watch page's "In playlists" chips.
- Followed channels are stored and toggled from the watch page.
- Liked and Library membership are derived from the profile that owns the
  content, so saving from another profile no longer hides the item.

### Player
- Audio tracks: labels are humanised ("English · Stereo"), the selected track
  is detected via `getAudioTracks()`, the choice is remembered per title with
  `language|label|codec|channels`. When the engine cannot report tracks (the
  Windows `video_player_media_kit` backend), the audio sheet explains that
  switching is unsupported instead of hiding silently.
- Subtitles: provider and Castle subtitle tracks are merged, a saved subtitle
  preference auto-loads, `V` or the CC button cycles Off/track, cues are
  cached and preferred from `sub_<title>` preferences. The parser handles SRT
  and WebVTT (including `mm:ss`), strips HTML/ASS tags, sorts cues and
  binary-searches the active cue.
- Control bar adds Next episode and a CC button with the active language, and
  shows the active speed. Speed presets now go up to 3x.
- `Alt+Enter` / Numpad Enter toggles fullscreen; hover pauses the auto-hide
  timer and hides the cursor when idle; shortcuts are built once.
- Stream resolution errors from extensions are shown in the loading/error
  frame, with Retry and Switch source.
- Mini player hides while the Watch page or another full page is on top.

### Desktop & deep links
- `cloudstreamrepo://` links open Streamix and offer to add the repository on
  Android (VIEW intent) and Windows (launch argument); lifecycle resume also
  checks pending links.
- Closing the window or exiting through the lifecycle callback shuts down the
  desktop extension host JVM cleanly.

### Diagnostics & installer
- New diagnostics ring buffer captures `debugPrint` output and startup details.
- Settings -> About: **Export diagnostics** saves a report (version, OS,
  resolved jar/java, provider state, extension list, log tail) to
  `Documents/Streamix` and copies it to the clipboard.
- Installer uninstall now asks whether to also delete app data
  (`%APPDATA%\com.streamix\Streamix`).

## Known limits

- Windows audio-track switching is not supported by the `video_player_media_kit`
  backend; the player says so in the Audio sheet.
- Desktop does not render Android `Plugin.openSettings` login views.
- Shorts still use their own player (no audio tracks/speed/failover).
- Windows executables are not Authenticode-signed.
- Real Google sign-in, PiP and D-pad flows require a physical device to verify.

---

## Previous releases

See `D:\Streamix\RELEASE_NOTES.md` for the full history of 1.1.2, 1.1.1, 1.1.0 and 1.0.6.
