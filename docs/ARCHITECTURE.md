# How Pilnigs Mp3 Player works

[README](../README.md) · Source files in `src/` · Build instructions in [README](../README.md#for-developers)

## Playback and windows

`main.m` starts the AppKit event loop. `AppDelegate` constructs the database, library, player and window controllers. Menus, keyboard shortcuts and on-screen controls dispatch actions through these controllers.

```text
AppDelegate
├── PlayerController ── AudioEngine ── AVAudioEngine
│   ├── LibraryManager / PlaylistManager
│   ├── SoundManager / HistoryManager
│   └── FileOrganizer / DestinationManager / SortSessionManager
├── MainWindowController
│   ├── PlayerWorkspace ── ScreenView + docked panels
│   └── ScreenEditor ── EditorCanvas + ScreenStore
└── MiniPlayerWindowController
```

`PlayerController` owns the current queue, song and playback position. A `PlayerState` snapshot updates both player views. Mini and Full share one engine. The screen designer uses a separate window. `ScreenStore` persists the custom controls in SQLite. `PlayerWorkspace` saves dock order, orientation, sizes and zoom in user defaults.

The Library, Audio Editor and Audio Effects controllers expose `DockContent` views. Each edge can hold several panels. The toolbar remains reachable while a save prompt floats above the panels. The editor follows the current player song or uses a separate preview engine for an independently opened file.

## Editing and file updates

1. `WaveformView` draws the peaks, red playhead, blue selection handles and markers. `AudioEditorWindowController` translates between original-file time and the edited segments. Dragging the playhead preserves the playback state.
2. `AudioEditState` keeps the timeline, fades, gain and selection in memory. Per-file drafts last for the session. `SoundManager` persists effect changes, checkbox states and named versions separately.
3. Save and Export from either panel use `writeSong:update:`. The controller copies the marked range and captures active effects for the job. The source path stays fixed when the queue advances.
4. `SongWriter` stages audio beside the destination on a background queue. `AudioEditor` renders the timeline and `AudioEngine` handles effects. Conversion uses macOS `afconvert` or optional LAME for MP3. The writer checks source attributes and duration and validates the rendered duration.
5. Export uses a new destination. A confirmed update copies the original into `.Easy Player Backups/<unique ID>/`, checks it byte for byte and replaces the source. `HistoryManager` records the backup path. Recovery is manual through Show Backup or History & Recovery.
6. The main thread refreshes the library and reloads the rendered track if it is still current. `SoundManager` stores a disabled snapshot of the rendered settings, clears the default version and disables earlier changes to avoid applying effects twice. Cached analysis is invalidated.

## Library and storage

`Database.m` serialises SQLite work on a background queue. The database is at `~/Library/Application Support/Easy Player/library.sqlite`. Defaults use the `local.easyplayer` domain. Folder scans, USB volume events and manual refreshes update the library.

| Tables | Role |
| --- | --- |
| `tracks` | Volume and path identity, file information, tags, play counts, ratings and cached analysis |
| `playlists`, `playlist_items`, `smart_playlists` | Ordered track references and filter rules |
| `history`, `destinations`, `sort_sessions` | Actions, recovery information, Quick Sort targets and progress |
| `changes`, `versions`, `version_changes`, `presets` | Per-song effect rows, named combinations and EQ presets |
| `screens`, `bookmarks`, `device_sound_profiles`, `key_bindings` | Layouts, notes, output profiles and shortcuts |

The current schema is migration 5. Append migrations to the numbered list in `Database.m` so existing installations receive each upgrade once. Keep SQL compatible with the minimum macOS target.

## Building

Use the [build and verification commands](../README.md#build-and-run). The installer and portable filenames are defined in `build.sh`. The app inside the disk image is named Pilnigs Mp3 Player. The portable ZIP preserves the complete app bundle for browser downloads.
