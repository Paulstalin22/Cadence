# Cadence

Synced, word-by-word lyrics on your Mac's lock screen, for Spotify and Apple Music.

Lock your Mac while music plays and the words appear over the lock screen, lighting up as they're sung,
with the album cover moving slowly behind them. Touch the keyboard or trackpad and they step aside so
you can type your password.

![All 23 lyric styles](docs/styles.png)

## Features

- **Word-by-word timing** from [LRCLIB](https://lrclib.net), falling back to line timing when that's all there is.
- **23 styles** in four groups: Lines, Moving Words, Scenes and Screens.
- **Album cover backdrop**: the cover drifts behind the lyrics, or melts into flowing colour.
- **Album colours**: words light up in the brightest colour on the cover.
- **Moods**: Cadence reads how each line feels (in love, heartbroken, missing you, hyped, chilling,
  fired up, dreaming). Terminal writes `love.confess("…")` or `heart.ache("…")`, Chat adds reactions,
  Alerts titles each card by feeling. Optional **mood effects** fill the lock screen to match: hearts,
  rain, mist, club lights, fireflies, embers, golden rays.
- **Lock screen first**: lyrics show only on the lock screen by default, so they never get in the way
  while you work. They can also float over the desktop.
- **Customise** size, font (8 typefaces), text and highlight colours, position, and which displays show lyrics.
- **Timing fixes**: nudge lyrics earlier or later; saved per song.
- Keeps the screen awake while music plays (optional). Opens at login. Lives in the menu bar.

![Mood effects](docs/moods.png)

## Install

1. Download `Cadence-<version>.dmg` from [Releases](../../releases), open it and drag **Cadence** to
   **Applications**.
2. Open Cadence. Because it isn't signed with an Apple Developer ID, macOS will warn you the first
   time: open **System Settings → Privacy & Security** and click **Open Anyway**.
3. Play a song in Spotify or Music. When macOS asks whether Cadence may control it, click **Allow**.
4. A short guide shows you around. Then lock your Mac (Control-Command-Q).

## Requirements

- macOS 14 Sonoma or later, on Apple silicon or Intel.
- Spotify or Apple Music (the desktop apps). Other players, web players and browsers aren't supported:
  macOS only lets apps read the current song and position from players that offer AppleScript.
- An internet connection to fetch lyrics.

## Build from source

Needs the Xcode Command Line Tools (`xcode-select --install`) or Xcode.

```bash
./build.sh      # builds Cadence.app (Apple silicon + Intel)
./release.sh    # builds Cadence-<version>.dmg
```

Hidden options useful while working on styles, which draw to PNG files without music or a locked screen:

```bash
Cadence.app/Contents/MacOS/Cadence --render-styles <folder>
Cadence.app/Contents/MacOS/Cadence --render-moods <folder>
Cadence.app/Contents/MacOS/Cadence --lookup "<title>" "<artist>" "<album>" <seconds>
```

## How it works

| Part | File |
|---|---|
| Reads the song and position from Spotify and Music (AppleScript, every 0.75 s) | `NowPlaying.swift` |
| Fetches and parses lyrics, including per-word timing | `Lyrics.swift`, `WordTiming.swift` |
| Keeps time between reads and loads artwork | `Engine.swift` |
| The see-through, click-through lyric windows | `Overlay.swift` |
| Puts the windows above the lock screen; hides on input | `LockScreen.swift` |
| The styles | `Styles.swift`, `MoreStyles.swift` |
| Moods and mood effects | `Mood.swift` |
| The settings window and first-run guide | `SettingsWindow.swift` |

## Privacy

Cadence sends only the song's title, artist, album and length to LRCLIB to find lyrics. Nothing else
leaves your Mac: no accounts, no analytics. A log for troubleshooting is kept at
`~/Library/Logs/Cadence.log`.

## Known limits

- **Private macOS APIs**: showing windows over the lock screen uses undocumented parts of macOS
  (SkyLight). A future macOS update could break it, and it rules out the Mac App Store.
- **Lyrics coverage**: songs that LRCLIB doesn't have, or has without timing, show no lyrics.
- **Unsigned**: Gatekeeper warns on first open (see Install).

## Credits

Lyrics from [LRCLIB](https://lrclib.net). Cadence isn't affiliated with Spotify or Apple.

## Licence

[MIT](LICENSE)
