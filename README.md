# Streamix

Current release: **v1.1.4** (build `1.1.4+289`). See `RELEASE_NOTES.md`.

Streamix is a media app for movies, series, YouTube, and adult videos/shorts on **Android** and **Windows PC**. It uses a three-profile model so each kind of content has its own home feed, search history, library, watch progress, and recommendations.

## Profiles

| Profile | Content | Main sources |
| --- | --- | --- |
| Movies | Movies and series with seasons/episodes | Castle / Plavio + CloudStream extensions |
| YouTube | YouTube videos and shorts | Direct YouTube extraction (`youtube_explode_dart`) |
| Adult | Adult videos and vertical shorts | PornHat, FikFap, RedGifs fallback + NSFW CloudStream extensions |

The Adult profile is private by default: it is locked behind a 4-digit PIN, its thumbnails are blurred in the library until revealed, and Android's `FLAG_SECURE` hides its content from the recents screen and screenshots while active.

## Screenshots

### Android

<p>
  <img src="snippets/android/android-1.jpg" width="220" alt="Android screenshot 1" />
  <img src="snippets/android/android-2.jpeg" width="220" alt="Android screenshot 2" />
  <img src="snippets/android/android-3.jpeg" width="220" alt="Android screenshot 3" />
  <img src="snippets/android/android-4.jpeg" width="220" alt="Android screenshot 4" />
  <img src="snippets/android/android-5.jpeg" width="220" alt="Android screenshot 5" />
</p>

### Windows

<p>
  <img src="https://raw.githubusercontent.com/Shabd45261/Streamix-PC/main/snippets/pc/pc-1.jpg" width="420" alt="PC screenshot 1" />
  <img src="https://raw.githubusercontent.com/Shabd45261/Streamix-PC/main/snippets/pc/pc-2.jpg" width="420" alt="PC screenshot 2" />
  <img src="https://raw.githubusercontent.com/Shabd45261/Streamix-PC/main/snippets/pc/pc-3.jpg" width="420" alt="PC screenshot 3" />
  <img src="https://raw.githubusercontent.com/Shabd45261/Streamix-PC/main/snippets/pc/pc-4.jpg" width="420" alt="PC screenshot 4" />
  <img src="https://raw.githubusercontent.com/Shabd45261/Streamix-PC/main/snippets/pc/pc-5.jpg" width="420" alt="PC screenshot 5" />
</p>

## Features

- Material 3 Expressive UI with a horizontal pager: Home, Shorts, Search, Library, Settings.
- Profile switcher (tap, long-press, or drag up/down) and per-profile data.
- Hero carousel, movie/series posters, YouTube 16:9 cards, and shorts rows.
- Vertical shorts player with preloading, a sliding cache window, likes/dislikes, and channel pages.
- Movie/series detail pages with trailer, cast, recommendations, episode lists and **Add to Library**.
- Player with loading/retry states while sources resolve, minimize-to-mini-player, resize modes, seek gestures, speed, quality/source switching, audio tracks, subtitles, resume, and PiP (Android).
- Automatic source failover: if a stream does not start or dies, the player tries the next working source and offers Retry when none are left.
- **No ads anywhere** â€” no pre-roll, no VAST/ExoClick, no launch ad.
- **CloudStream extensions on Android and Windows PC**: Settings â†’ Extensions manages repositories (URL, shortcode or the CloudStream wiki index), downloads, updates, enables or removes `.cs3` packages, and picks the active provider per profile. On Windows the app ships its own JVM extension host (`exthost\streamix-exthost.jar`) with a bundled trimmed Java 17 runtime, so no Java install is required.
- Learning feed: on-device ranking from likes, opens, and watch time (stored per profile).
- Library with Continue Watching, Library (saved), Liked, History, playlists/collections and finished items.
- Search with query expansion/autocomplete fallbacks, recent searches, and channel results.

## Requirements

- Flutter 3.44+ / Dart 3.12+
- Android SDK with a device or emulator (min SDK 24)
- Java 17 (Android Gradle builds and the desktop extension host)
- Windows desktop builds: Visual Studio 2022 with the **Desktop development with C++** workload

## Build

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

The release APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

### Windows desktop

The desktop build bundles the CloudStream extension runtime. Build it once (JDK 17 required):

```powershell
cd desktop_ext_host
.\gradlew.bat fatJar
jlink --add-modules java.base,java.logging,java.xml,java.naming,java.sql,java.desktop,java.net.http,jdk.unsupported,jdk.crypto.ec,jdk.zipfs --strip-debug --no-header-files --no-man-pages --compress=2 --output runtime
cd ..
```

`tool\build_exthost.ps1` runs `gradlew.bat fatJar` and, when missing, creates the trimmed Java 17 runtime with `jlink`. Then build, bundle `exthost\` and zip the runnable folder (or run `tool\release.ps1` for the full analyze/test/host/Windows/installer/APK pipeline):

```powershell
powershell -ExecutionPolicy Bypass -File windows\build_windows.ps1
```

`desktop_ext_host` is a standalone Kotlin/JVM Gradle project (`gradlew.bat fatJar` â†’ `build\dist\streamix-exthost.jar`). It loads CloudStream `library` 4.9.1 + `library-jvm` 4.9.1, unpacks `.cs3` files and talks newline-delimited JSON with the Flutter app. The host outputs the jar at `build\dist\streamix-exthost.jar`; `build_windows.ps1` copies it and `desktop_ext_host\runtime\` into `Release\exthost\`.

The executable is `Streamix.exe`, written under `build\windows\x64\runner\Release\`. It must stay next to the `data` folder, DLLs and `exthost` folder, so distribute the whole Release folder, the generated zip, or the NSIS installer (`..\installer\Streamix.nsi`).

Desktop notes: mouse and trackpad dragging is enabled for the pager and the shorts feed. Full screen (`F` / `F11` / the player button) covers the Windows taskbar, and player controls appear on mouse move and hide automatically.

### Desktop controls

- **Keyboard:** `Ctrl+Tab` / `Ctrl+Shift+Tab` (or `Ctrl+Left/Right`) switch tabs, `Ctrl+P` switches profile, `Ctrl+F` opens search, `F1` shows all shortcuts, `Esc` goes back.
- **Mouse:** wheel and drag scroll; back/forward buttons navigate; right-drag left/right switches tab.
- **Touch:** two-finger scroll/pan, two-finger tap play/pause, three-finger swipe left/right for tabs and up/down for profiles.
- **Player:** `Space`/`K` play-pause, `J`/`L` or arrows seek, up/down volume, `F` full screen, `S` player menu, `P` picture-in-picture (Android), `Esc` exit full screen / close. Video playback on Windows is backed by `media_kit` (libmpv) through `video_player_media_kit`; Android keeps the official ExoPlayer implementation.

### Release signing

The signing key is **not** included in this repository. Create `android/key.properties`:

```properties
storeFile=../release.jks
storePassword=your_store_password
keyAlias=your_key_alias
keyPassword=your_key_password
```

Place the keystore at `android/release.jks`. Without `key.properties`, release builds fall back to debug signing so the project still builds.

## Install

Download the latest signed APK from the [Releases](https://github.com/Shabd45261/Streamix/releases) page and install it on an Android device:

```bash
adb install -r Streamix-flutter-latest.apk
```

On Windows run `StreamixSetup.exe` (installs per-user to `%LOCALAPPDATA%\Streamix`) or extract `Streamix-windows-latest.zip` and run `Streamix.exe`.

## Project layout

```
lib/
â”œâ”€â”€ main.dart              # app entry point
â”œâ”€â”€ app_state.dart         # profiles, history, library, privacy state
â”œâ”€â”€ app_version.dart       # single release version constant
â”œâ”€â”€ models.dart            # shared data models
â”œâ”€â”€ player_session.dart    # playback session, failover, progress
â”œâ”€â”€ desktop/               # desktop window/title-bar integration
â”œâ”€â”€ screens/               # home, shorts, search, library, detail, player, channel, settings
â”œâ”€â”€ services/              # content providers, extensions, feed learning, fuzzy search, HTTP
â”œâ”€â”€ watch/                 # watch page + launcher
â”œâ”€â”€ widgets/               # shared UI, media actions, profile switcher, privacy lock
â””â”€â”€ theme.dart             # Material 3 theme
android/                   # Android runner, extension host channel and signing configuration
desktop_ext_host/          # Kotlin/JVM CloudStream extension host for Windows
windows/                   # Windows runner (native fullscreen channel) and build script
assets/                    # profile artwork and app icon
```

## Extensions

- Android: `MainActivity.kt` + `ExtensionHost.kt` load `.cs3` plugins through the CloudStream `library` classes.
- Windows: `lib/services/extension_bridge.dart` launches `exthost\runtime\bin\java.exe -jar exthost\streamix-exthost.jar`; `desktop_ext_host\src\main\kotlin\com\streamix\exthost\Main.kt` speaks the same host protocol as Android.
- Both feed `ProviderRegistry`, which handles profile filtering (`supportedTypes`), fallback to built-in scrapers, crash recovery and the active provider per profile.

## Updates

The app checks the latest GitHub release for its platform and offers a download when a newer version is published; Settings â†’ About has a manual **Check for updates** action.

- Android: https://github.com/Shabd45261/Streamix/releases
- Windows PC: https://github.com/Shabd45261/Streamix-PC/releases

The Windows build and portable package are also published in the [Streamix-PC](https://github.com/Shabd45261/Streamix-PC) repository.

## Notes

- Streamix is a client for third-party content providers. Provider availability can change, and some sources may stop working without notice. The app marks source health and automatically switches when a source fails.
- All personal data (history, likes, watch progress, recent searches, feed signals) stays on the device in `SharedPreferences`.
- Streamix contains no advertising SDKs or ad playback code.

## License

Private project. All rights reserved.
