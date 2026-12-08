# Streamix

Streamix is an Android media app for movies, series, YouTube, and adult shorts. It uses a three-profile model so each kind of content has its own home feed, search history, library, watch progress, and recommendations.

## Profiles

| Profile | Content | Main sources |
| --- | --- | --- |
| Movies | Movies and series with seasons/episodes | Castle / Plavio meta and stream providers |
| YouTube | YouTube videos and shorts | Direct YouTube extraction (`youtube_explode_dart`) |
| Adult | Adult videos and vertical shorts | PornHat, FikFap, RedGifs fallback |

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

- Material 3 UI with a horizontal pager: Home, Shorts, Search, Library, Settings.
- Profile switcher (tap, long-press, or drag up/down) and per-profile data.
- Hero carousel, movie/series posters, YouTube 16:9 cards, and shorts rows.
- Vertical shorts player with preloading, a sliding cache window, likes/dislikes, and channel pages.
- Movie/series detail pages with trailer, cast, recommendations, and episode lists.
- Player with minimize-to-mini-player, resize modes, seek gestures, speed, quality/source switching, audio tracks, subtitles, resume, and PiP.
- Automatic source failover: if a stream does not start or dies, the player tries the next working source and closes when none are left.
- Learning feed: on-device ranking from likes, opens, and watch time (stored per profile).
- Library with continue watching, watchlist, liked videos, history, playlists, and finished items.
- Search with query expansion/autocomplete fallbacks, recent searches, and channel results.
- Ads: once-per-day launch ad and a pre-roll ad before normal video plays (no ads in Shorts). VAST/ExoClick with click-through redirect and safe fallback.

## Requirements

- Flutter 3.44+ / Dart 3.12+
- Android SDK with a device or emulator (min SDK 24)
- Java 17

## Build

```bash
flutter pub get
flutter analyze
flutter build apk --release
```

The release APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

### Windows desktop

Windows builds need **Visual Studio 2022** with the **Desktop development with C++** workload (MSVC, Windows SDK, CMake and Ninja). This requires administrator rights.

Once the toolchain is installed:

```powershell
flutter build windows --release
```

or use the helper script, which also zips the runnable folder:

```powershell
powershell -ExecutionPolicy Bypass -File windows\build_windows.ps1
```

The executable is `Streamix.exe`, written under `build\windows\x64\runner\Release\`. It must stay next to the `data` folder and DLLs, so distribute the whole Release folder or the generated zip.

Desktop notes: mouse and trackpad dragging is enabled for the pager and the shorts feed.

### Desktop controls

- **Keyboard:** `Ctrl+Tab` / `Ctrl+Shift+Tab` (or `Ctrl+Left/Right`) switch tabs, `Ctrl+P` switches profile, `Ctrl+F` opens search, `F1` shows all shortcuts, `Esc` goes back.
- **Mouse:** wheel and drag scroll; back/forward buttons navigate; right-drag left/right switches tab.
- **Touch:** two-finger scroll/pan, two-finger tap play/pause, three-finger swipe left/right for tabs and up/down for profiles.
- **Player:** `Space`/`K` play-pause, `J`/`L` or arrows seek, up/down volume, `F` resize, `S` player menu, `P` picture-in-picture, `Esc` close.
- **Shorts:** `Space` play-pause, up/down previous/next, `L` like, `D` dislike, `Esc` close. Video playback on Windows is backed by `media_kit` (libmpv) through `video_player_media_kit`; Android keeps the official ExoPlayer implementation.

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

## Project layout

```
lib/
├── main.dart              # app entry point
├── app_state.dart         # profiles, history, library, privacy state
├── models.dart            # shared data models
├── player_session.dart    # playback session, failover, progress
├── screens/               # home, shorts, search, library, detail, player, channel, settings
├── services/              # content providers, feed learning, fuzzy search, HTTP
├── widgets/               # shared UI, ad overlay, media actions, profile switcher, privacy lock
└── theme.dart             # Material 3 theme
android/                   # Android runner and signing configuration
assets/                    # profile artwork and app icon
```

## Updates

The app checks the latest GitHub release for its platform and offers a download when a newer version is published:

- Android: https://github.com/Shabd45261/Streamix/releases
- Windows PC: https://github.com/Shabd45261/Streamix-PC/releases

The Windows build and portable package are also published in the [Streamix-PC](https://github.com/Shabd45261/Streamix-PC) repository.

## Notes

- Streamix is a client for third-party content providers. Provider availability can change, and some sources may stop working without notice. The app marks source health and automatically switches when a source fails.
- All personal data (history, likes, watch progress, recent searches, feed signals) stays on the device in `SharedPreferences`.
- Ads are provided by ExoClick; when no ad fills, a short branded fallback is shown instead of blocking the app.

## License

Private project. All rights reserved.
