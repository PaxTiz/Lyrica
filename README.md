# MenuBar Lyrics

Shows live Apple Music lyrics in the Mac menu bar, karaoke style.

The app creates its own Live Activity next to the Apple Music one: macOS does not let an app modify
another app's activity.

## Features

- Current line in the menu bar, filling in as it is sung
- On click: artwork, title, previous and upcoming lines, song progress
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
position. To start the app with your Mac, add it in System Settings → General → Login Items.

To try the display without music or network access, quit the app, then run:

```sh
open /Applications/MenuBarLyrics.app --args --demo
```

## Settings

Click the speech bubble icon in the menu bar. The app's interface is in French.

| Setting | Effect |
| --- | --- |
| Affichage (display) | Live Activity, plain text in the menu bar, or both |
| Largeur de l'activité (activity width) | "Compacte" with artwork, or "Large" (wide) with more text and no artwork |
| Synchronisation (sync) | Moves the lyrics earlier or later in 0.2 s steps |
| Rechercher à nouveau les paroles (search again) | Looks up the lyrics again for the current song |

## Troubleshooting

- **Nothing shows up:** open the app's menu, which states the cause (no lyrics, access denied, Live
  Activities turned off). The activity also disappears after 2 minutes on pause.
- **Access to Music denied:** System Settings → Privacy & Security → Automation. macOS may ask again after
  a rebuild, because the app is signed locally.
- **Duplicate Apple Music activity:** turn it off in System Settings → Menu Bar.
- **Lyrics out of sync:** adjust "Synchronisation".
- **Wrong lyrics stuck in the cache:** delete `~/Library/Caches/MenuBarLyrics`.

## Limitations

- Only the Music app is supported, not browser playback or Spotify.
- Not every song has synced lyrics on LRCLIB.
- LRCLIB gives the start time of each line, not of each word. The fill speed is therefore estimated from
  the length of the text.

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
| `Core/` | LRC format, LRCLIB client, artwork lookup |
| `Shared/` | Data exchanged with the widget extension |
| `Widget/` | Live Activity views |
| `Tests/` | Tests for `Core/` |

macOS 27.3 quirks to know before changing the code:

- **Starting the activity:** macOS refuses it from apps that are not in the foreground.
  `LiveActivityController` briefly shows a transparent 1 px window, without taking focus.
- **Width:** each compact region is limited to about 110 pt, which is why long lines are split.
- **Fill:** a timed `ProgressView` does not work as a mask. The app sends animation steps instead
  (`LRC.fillSteps`), and each segment must first appear empty.
- **Size:** an activity's state is limited to 4 KB, artwork included.
- **Extension cache:** macOS keeps using the old version if the build number does not change. `build.sh`
  sets a new one every time.
