<p align="center">
  <img src="docs/screenshots/icon.png" width="92" alt="Pilnigs Mp3 Player icon">
</p>
<h1 align="center">Pilnigs Mp3 Player</h1>
<p align="center">
  <strong>Listen, organise and trim your local music on Mac.</strong><br>
  Open a folder, build a playlist for a USB drive, or cut a long intro while the next song plays.
</p>
<p align="center">
  <strong>1.1</strong> &nbsp; · &nbsp; macOS 10.13+ &nbsp; · &nbsp; Intel &amp; Apple Silicon &nbsp; · &nbsp; Offline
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
- **View → Screen Layout → Edit Screen** opens the layout designer in a separate window. Add controls, resize them and save your layout. Use **⌘+** or **⌘−** to zoom the player and **⌘0** to reset it. Narrow panes scroll to keep controls readable.
- **View → Appearance** offers Light, Dark and Follow System.


<p align="center"><img src="docs/screenshots/mini.png" width="440" alt="Mini Player with seek bar, playback, favourite and Full Player buttons"></p>


## Make a playlist for a USB drive


Create a playlist in **Library** and add songs from different folders. Drag rows or use the arrows to set the playing order. On narrow panels, look under **Actions**.


Choose **Copy as 001, 002…** to create numbered copies on your drive. This helps devices that play tracks in filename order. **Rename to 001, 002…** changes the original filenames in place.

## Run the tests

On a Mac with Xcode Command Line Tools, run `bash tests/run.sh` from the repository root.
The suite builds the app sources with a test entry point, creates short noise recordings and a temporary SQLite library, then checks library operations, editing, export, backup recovery, playback state and window layouts.
Pass an existing folder as an absolute path to save AppKit captures there.

GitHub Actions runs the suite and builds the universal app, DMG and ZIP on pushes and pull requests.
For release testing, also listen through real audio devices, try media keys, switch displays, drag files from Finder, test USB disconnection and install the DMG on a second Mac.

## License

Pilnigs Mp3 Player is licensed under the MIT License. See [LICENSE](LICENSE).
