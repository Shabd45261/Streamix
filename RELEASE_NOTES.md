# Streamix v1.0.0-flutter (278)

The Flutter rebuild that supersedes the older Kotlin app. Same three-profile concept - **Movies**, **YouTube** and a private **Adult** profile - rebuilt with a Material 3 interface for Android and Windows desktop.

## Highlights

- Per-profile library, history, watchlist, likes and recent searches
- Rebuilt shorts player with preloading and a sliding cache window
- On-device learning feed and improved fuzzy search
- Channel pages, movie/series details, trailers and recommendations
- Player: automatic source failover, mini player, resize, subtitles, speed, audio tracks and resume
- Adult privacy: PIN lock, blurred thumbnails, `FLAG_SECURE` on Android and fully separate history
- Native Windows desktop build (`Streamix.exe`)

## Artifacts

- `Streamix-flutter-latest.apk` - signed Android release (updates over the previous build, same package and signing key)
- `Streamix-windows-latest.zip` - portable Windows build; extract and run `Streamix.exe`

## Notes

- Windows video playback uses `media_kit` (libmpv); Android keeps ExoPlayer.
- On Windows, `FLAG_SECURE` is Android-only; the Adult profile still uses the in-app PIN lock and hidden thumbnails.
- Third-party content providers can change or go offline. The app marks source health and switches automatically when a source fails.
