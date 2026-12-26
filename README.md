# MenuBar Lyrics

Shows live Apple Music lyrics in the Mac menu bar, karaoke style.

The app creates its own Live Activity next to the Apple Music one: macOS does not let an app modify
another app's activity.

## Features

- Current line in the menu bar, filling in word by word as it is sung
- On click: artwork, title, song progress and up to 9 other lines around the current one
- Heart button to add the song to your favorites in Music, or remove it
- "Add to Playlist" in the app's menu
- Tint taken from the album artwork
- ●●● dots during instrumental breaks
- Lyrics cached after the first listen

## Installation

Requires macOS 27.3 and Xcode 27.3. No developer account needed.

```sh
./build.sh
cp -R build/Build/Products/Release/MenuBarLyrics.app /Applications/
open /Applications/MenuBarLyrics.app
```

Play a song in Music and accept the access request: the app uses it to read the title and playback
position, and to change your favorites and playlists. To start the app with your Mac, add it in System
Settings → General → Login Items.

To try the display without music or network access, quit the app, then run:

```sh
open /Applications/MenuBarLyrics.app --args --demo
```

## Settings

Click the speech bubble icon in the menu bar.

| Setting | Effect |
| --- | --- |
| Display | Live Activity, plain text in the menu bar, or both |
| Activity Width | "Compact" with artwork, or "Wide" with more text and no artwork |
| Sync → This Song | Shifts the current song by 0.1 s steps, or aligns it with the line you hear starting. Remembered for each song |
| Sync → All Songs | Same shift for every song, for example with Bluetooth headphones |
| Search for Lyrics Again | Looks up the lyrics again for the current song |

## Troubleshooting

- **Nothing shows up:** open the app's menu, which states the cause (no lyrics, access denied, Live
  Activities turned off). The activity also disappears after 2 minutes on pause.
- **Access to Music denied:** System Settings → Privacy & Security → Automation. macOS may ask again after
  a rebuild, because the app is signed locally.
- **Duplicate Apple Music activity:** turn it off in System Settings → Menu Bar.
- **Lyrics out of sync:** when a line starts, click Sync → "Align with the Line Starting Now".
- **Wrong lyrics stuck in the cache:** delete `~/Library/Caches/MenuBarLyrics`.

## Limitations

- Only the Music app is supported, not browser playback or Spotify.
- Not every song has synced lyrics on LRCLIB.
- Only some songs have word-level timing. For the others, LRCLIB gives the time of each line and the fill
  speed is estimated from the length of the text. The app's menu says which one is in use.

## Data sent

- **[LRCLIB](https://lrclib.net):** title, artist, album and duration, to find the lyrics.
- **Apple (iTunes API, then the Apple Music website if needed):** artist and title, only when Music does not
  provide the artwork, which happens with streamed songs.

## Development

```sh
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer \
  xcodebuild -project MenuBarLyrics.xcodeproj -scheme MenuBarLyrics -derivedDataPath build test
```

| Folder | Contents |
| --- | --- |
| `App/` | Reads the Music state, picks the line, manages the activity and the menu |
| `Core/` | Lyrics formats, LRCLIB client, playback clock, display timeline, artwork lookup |
| `Shared/` | Data exchanged with the widget extension |
| `Widget/` | Live Activity views |
| `Tests/` | Tests for `Core/` |

macOS 27.3 quirks to know before changing the code:

- **Starting the activity:** macOS refuses it from apps that are not in the foreground.
  `LiveActivityController` briefly shows a transparent 1 px window, without taking focus.
- **Width:** each compact region is limited to about 110 pt, which is why long lines are split.
- **Fill:** a timed `ProgressView` does not work as a mask. Each word is a strip with its own animation
  delay instead, so one update schedules up to 2 s of singing. A segment must first appear empty, which is
  why the next line and the next chunks are sent in advance, hidden.
- **Update limit:** after 240 updates, macOS calls the activity "chatty" and accepts one update per second.
  It drops or delays the others, which shows as late lyrics after about 2 minutes. `Timeline.updates` stays
  under that limit. To check: `log stream --debug --predicate 'eventMessage CONTAINS "pended"'`.
- **Buttons:** a `LiveActivityIntent` is never delivered to an app signed without a developer account, and a link
  closes the expanded view. The heart runs in the extension instead, which notifies the app.
- **Playlists:** Music only accepts songs from the library, so a streamed song is added to the library first.
- **Favorites:** adding one takes Music about 3 s, during which it loses other changes. `LyricsEngine` checks the
  result and tries again. A streamed song also has its own copy in the library, and removing the favorite only
  works on that copy.
- **Latency:** an update takes about 0.2 s to show up. `LyricsEngine.displayLatency` compensates for it.
- **Choosing lyrics:** LRCLIB often has several versions of a song, some of them out of sync. `LyricsService`
  keeps the one whose timing agrees best with the others, and prefers word-level timing.
- **Size:** an activity's state is limited to 4 KB, artwork included.
- **Extension cache:** macOS keeps using the old version if the build number does not change. `build.sh`
  sets a new one every time. A widget process that is already running can still survive an update: if the
  activity does not show up after changing `LyricsAttributes`, quit the app and run `pkill -x LyricsWidget`.
