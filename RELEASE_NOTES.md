# Streamix v1.0.1 (279)

Performance, desktop polish and playback reliability. Works on Android and Windows.

## Highlights

- Progressive YouTube home loading, search caching and lazy autocomplete lookups
- YouTube quality picker: Auto (HLS) plus every muxed rendition
- Responsive Windows layout: navigation rail, search grid, channel grids and width caps
- Desktop input: keyboard shortcuts, mouse back/forward, right-drag tabs, multi-touch gestures
- Shorts keyboard controls on YouTube and Adult: Up/Down scroll, Space play/pause, L like, D dislike, Esc close
- Hero carousel is keyboard navigable (Left/Right move, Enter opens)
- Seeking now tries other sources automatically when a stream cannot jump to a timestamp
- Ads retry, reuse the last working creative across launches, and restart for every trigger (launch, 15 min, profile switch)
- In-app update prompt for GitHub releases on both platforms
- Adult shorts feed is warmed at profile switch and cached for faster opening

## Artifacts

- `Streamix-flutter-latest.apk` - signed Android release (62.5 MB), also in `dist/`
- `StreamixSetup.exe` - Windows installer (installs to `%LOCALAPPDATA%\Streamix`)
- `Streamix-windows-latest.zip` - portable Windows build

## Version tags

- Android / main repo: `v1.0.1-flutter`
- Windows / PC repo: `v1.0.1-pc`

## Notes

- Windows video playback uses `media_kit` (libmpv); Android keeps ExoPlayer.
- `FLAG_SECURE` is Android-only; the Adult profile still uses the in-app PIN lock and hidden thumbnails on Windows.
- Third-party content providers and ad fill can change without notice. The app marks source health, switches when a source fails, and falls back to a house ad when no ad is available.
