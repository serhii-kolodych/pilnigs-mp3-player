<p align="center">
  <img src="docs/screenshots/icon.png" width="92" alt="Pilnigs Mp3 Player icon">
</p>
<h1 align="center">Pilnigs Mp3 Player</h1>
<p align="center">
  <strong>Listen, organise and trim your local music on Mac.</strong><br>
  Open a folder, build a playlist for a USB drive, or cut a long intro while the next song plays.
</p>
<p align="center">
  <strong>2.2.3</strong> &nbsp; · &nbsp; macOS 10.13+ &nbsp; · &nbsp; Intel &amp; Apple Silicon &nbsp; · &nbsp; Offline
</p>
<p align="center">
  <a href="https://github.com/serhii-kolodych/pilnigs-mp3-player/tree/main/dist"><strong>Download the latest release</strong></a>
</p>

![Dark workspace with a music library on the left, playback controls in the centre, a ten-band equaliser on the right and a waveform below](docs/screenshots/workspace.png)

[Install](#install-on-your-mac) · [First play](#play-your-first-song) · [Organise](#make-a-playlist-for-a-usb-drive) · [Edit](#trim-a-song-and-save-it) · [Shortcuts](#keyboard-shortcuts) · [Developers](#for-developers)

## Install on your Mac

Open the repository’s [`dist/` folder](dist/) and choose one of the three ready-to-use downloads. The source repository intentionally excludes private project notes and audio samples. The installer, portable app bundle and portable ZIP are committed there so regular users can download them without building the project.

| Choose | How to open it |
| --- | --- |
| **Pilnigs Mp3 Player Install.dmg** | Double-click the disk image. Drag **Pilnigs Mp3 Player** onto **Applications**, eject the disk image, then open **Pilnigs Mp3 Player** from Applications. |
| **Pilnigs Mp3 Player Portable.zip** | Double-click the ZIP to extract **Pilnigs Mp3 Player Portable.app**. Move the app to a folder of your choice and double-click it. |
| **Pilnigs Mp3 Player Portable.app** | Download the app bundle folder, move it to a folder of your choice and double-click it. The ZIP is usually more convenient because it preserves the bundle as one download. |

**Why the ZIP?** GitHub displays the `.app` bundle as a folder. The ZIP keeps the app and its executable permissions together in one download. The portable app still stores your library and preferences in your Mac user account.

This community build uses an ad hoc signature. macOS may ask you to review the app before the first launch. [Apple’s guide to opening downloaded apps](https://support.apple.com/en-us/102445)

## Play your first song

1. Click **Choose Folder** and pick a music folder or USB drive. Pilnigs Mp3 Player scans its subfolders and starts playback.
2. Use **Previous**, **Play/Pause** and **Next**. Drag the progress bar to jump to a different part. **Stop** in the top toolbar returns to the beginning.
3. Open **Library** to search and sort your tracks. Choose **View → Simple Mode** to return to the large buttons.

<p align="center"><img src="docs/screenshots/player.png" width="675" alt="Light appearance with large playback buttons, volume display and Choose Folder"></p>

**Reject this song** moves the file into a Rejected folder. To reverse a move, open **History & Recovery** with **⌘Y**, select the entry and use Undo.

### Make the player fit your screen

- **Mini Player** hides the full window. Choose **Full Player** to return to the same song and position.
- **Library**, **Audio Editor** and **Audio Effects** can share any edge. Use each panel’s edge icons to move it, the arrows to reorder it, and the dividers to resize it. Switch between a vertical stack and a horizontal row.
- **Screen → Edit Screen** opens the layout designer in a separate window. Add controls, resize them and save your layout. For a quick size change, use **⌘+** or **⌘−**.
- **View → Appearance** offers Light, Dark and Follow System.

<p align="center"><img src="docs/screenshots/mini.png" width="440" alt="Mini Player with seek bar, playback, favourite and Full Player buttons"></p>

## Make a playlist for a USB drive

Create a playlist in **Library** and add songs from different folders. Drag rows or use the arrows to set the playing order. On narrow panels, look under **Actions**.

Choose **Copy as 001, 002…** to create numbered copies on your drive. This helps devices that play tracks in filename order. **Rename to 001, 002…** changes the original filenames in place.

For a large collection, use **Quick Sort & Destinations** to assign number keys to folders or playlists. A key can move a file, copy it or add it to a playlist. Close the Audio Editor before using the number keys for sorting.

## Trim a song and save it

![Audio Editor showing the blue section to keep, grey ends to remove, red playhead, fades and export options](docs/screenshots/editor.png)

1. Open **Audio Editor**. Drag the **red cursor** to listen from a particular point. If you were paused, playback stays paused.
2. Press **0** for Start and **1** for End, or drag the **blue handles**. For a long intro, setting Start alone is enough. Double-click the waveform to select the whole timeline again.
3. Open **Audio Effects** to adjust EQ, loudness, speed or pitch. The per-song history lets you switch individual changes on and off. The header checkbox toggles the entire list.
4. Choose a save option in either panel. Both use the marked range and active effects. Check the song name if the editor is previewing a separate file.

| Action | What happens |
| --- | --- |
| **Export as new file** | Writes a separate copy. Choose an unused filename to keep the original and your draft. |
| **Save (Update)** | Shows the file, range and output duration for confirmation. Clicking the blue save button creates and verifies a backup, then replaces the original. |

![Save confirmation with the marked range, output duration, backup information and blue Save button](docs/screenshots/save.png)

You can play, stop or skip tracks while saving. The update stays attached to the song you confirmed. Click **Show Backup** to find the original, or **Done** to close the popup. Later, open **History & Recovery**, select **Updated audio · backup** and choose **Open in Finder**. Restore audio manually from that backup. Unsaved editor drafts last for the current session.

**Formats.** Play MP3, M4A, M4B, AAC, WAV, AIF/AIFF, CAF and FLAC. Export a copy as WAV, AIFF, CAF or M4A (AAC or Apple Lossless). Updating a FLAC file is also supported. Re-encoding can change audio quality and embedded tags.

**MP3 saving.** Playback works out of the box. Updating an MP3 or exporting a new MP3 requires the separately installed LAME encoder. With [Homebrew](https://brew.sh/), run `brew install lame` in Terminal. Pilnigs Mp3 Player looks in `/opt/homebrew/bin/lame` and `/usr/local/bin/lame`.

## Keyboard shortcuts

| Keys | Action |
| --- | --- |
| **Space** | Play or pause |
| **⌘←** / **⌘→** | Previous or next song, including while editing |
| **←** / **→** | Seek three seconds in the editor, or change songs with the editor closed |
| **↑** / **↓** | Raise or lower volume |
| **⌘L** · **⌘⇧A** · **⌘⌥E** | Open Library, Audio Editor or Audio Effects |
| **0** / **1** · **L** | Set Start or End, or loop the selection |
| **+** / **−** | Zoom the waveform |
| **⌘+** / **⌘−** / **⌘0** | Enlarge, shrink or reset the main controls |
| **⌘Z** · **⌘E** | Undo an editor operation or export the edited audio |
| **⌘⇧M** · **⌘⇧E** | Open Mini Player or Edit Screen |

---

## For developers

Pilnigs Mp3 Player is a native Objective-C and AppKit application. A shell script builds the app with Clang and the macOS SDK. Use a Mac with current Xcode Command Line Tools, Git and a toolchain that supports both Intel and Apple Silicon.

### Get the source

Install the tools once if needed with `xcode-select --install`. After installation, clone the repository.

```bash
git clone https://github.com/serhii-kolodych/pilnigs-mp3-player.git
cd pilnigs-mp3-player
```

For an existing checkout, run these from its root. Review local changes first, especially rebuilt files under `dist/`.

```bash
git status --short --branch
git switch main
git pull --ff-only origin main
```

### Publish this prepared checkout

Create an empty public GitHub repository named **pilnigs-mp3-player**. Leave its README, license and Git initialization unchecked because this checkout already contains its first commit. Then run:

```bash
cd /path/to/pilnigs-mp3-player
git remote add origin https://github.com/serhii-kolodych/pilnigs-mp3-player.git
git push -u origin main
```

The private working tree has a different Git repository and keeps `0_rules_pilnigs_mp3_player.md`. Do not add that file to this public checkout. Do not force-push this independent history over the older `mp3-player` repository.

### Build and run

```bash
./build.sh
open "dist/Pilnigs Mp3 Player Portable.app"
```

The script compiles every `src/*.m` with ARC for `x86_64` and `arm64`, links Apple frameworks and SQLite, generates the icon, signs the bundle ad hoc and builds the DMG and ZIP. It verifies the staged artifacts before replacing the three release items in `dist/`. The installer contains `Pilnigs Mp3 Player.app` and an Applications shortcut. The ZIP contains `Pilnigs Mp3 Player Portable.app`.

To rebuild from scratch, run `./build.sh` again. It recreates the object files and release staging directories.

### Verify a build

```bash
app="dist/Pilnigs Mp3 Player Portable.app"
plutil -p "$app/Contents/Info.plist"
lipo -archs "$app/Contents/MacOS/EasyPlayer"
codesign --verify --deep --strict --verbose=2 "$app"
hdiutil verify "dist/Pilnigs Mp3 Player Install.dmg"
unzip -tq "dist/Pilnigs Mp3 Player Portable.zip"
git diff --check
```

Expect both architectures, a valid local signature and passing archive checks. For a playback smoke test, open a folder of disposable audio copies, pause, drag the red cursor and set Start. Export a copy, then test Save (Update) while switching songs. Compare the backup to the original and check that the next track continues playing.

### Repository map

| Path | Purpose |
| --- | --- |
| `dist/` | Ready-to-download installer, portable app bundle and portable ZIP |
| [src/](src/) | Objective-C headers and implementations |
| [build.sh](build.sh) | Compiler flags, bundle version, signing, packaging and verification |
| [tools/make_icon.m](tools/make_icon.m) | Native icon generator used during the build |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | Runtime design, storage and file update flow |
| [docs/screenshots/](docs/screenshots/) | App icon and screenshots used in this guide |
| `0_rules_pilnigs_mp3_player.md` | Private local specification and work journal. It is intentionally excluded from this public repository. |
| `build/` | Ignored object files, icon assets, disk image staging and release staging |

### Where to start in the code

- [main.m](src/main.m) launches AppKit. [AppDelegate.m](src/AppDelegate.m) connects menus, keyboard events, playback and windows.
- [PlayerController.m](src/PlayerController.m) owns the queue. [AudioEngine.m](src/AudioEngine.m) runs the playback and offline effects graphs. [PlayerWorkspace.m](src/PlayerWorkspace.m) manages docking, zoom, playback controls and save popups.
- [AudioEditorWindowController.m](src/AudioEditorWindowController.m) maps waveform time to source time. [SongWriter.m](src/SongWriter.m) captures edits and effects, checks file identity, renders, verifies and backs up the source before an update.
- [Database.m](src/Database.m) manages SQLite migrations. [LibraryManager.m](src/LibraryManager.m), [SoundManager.m](src/SoundManager.m) and [HistoryManager.m](src/HistoryManager.m) handle tracks, per-song settings and the action log.

The library lives in `~/Library/Application Support/Easy Player/library.sqlite`. Preferences use the `local.easyplayer` domain. Audio backups live beside updated files in `.Easy Player Backups/<unique ID>/`. Use a separate macOS test account when you need an isolated library.

## License

This repository does not include a license file yet. Add the license you want to use before inviting others to reuse or redistribute the code.
