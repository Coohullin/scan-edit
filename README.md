<p align="center"><img src="docs/icon.png" width="128" alt="scan.edit icon"></p>

<h1 align="center">scan.edit</h1>

<p align="center">A small, quiet Mac app for finishing 35mm film scans.<br>
Fix colour casts, light, framing and dust, then export, without touching your originals.</p>

<p align="center"><img src="docs/screenshot.png" width="800" alt="scan.edit window"></p>

## What it does

- **Light**: Exposure, Contrast, Highlights, Shadows, Fade, plus an adjustable Auto balance.
- **Colour**: Warmth, Tint, Saturation, Auto colour, and a Pick Neutral Grey dropper.
- **Levels and Curves**: per channel, for crossover casts that differ between shadows and highlights.
- **Clean-up**: Sharpen in both directions, so negative values soften harsh scanner sharpening. Also Noise reduction and a dust-spot healing brush.
- **Crop, rotate and straighten**: crop keeps the photo's original shape by default, with other ratios available.
- **A whole roll at a time**:
  - Star ratings, an Album pick (P) and filters.
  - Copy and paste settings between photos, or apply them to every photo shown.
  - Before & After view and clipping warnings.
- **Export** to an `Edited` or `Album` folder beside your scans, or anywhere you choose. Full size or smaller. The original's metadata is kept.

Everything runs on your Mac's graphics card. Your scans are only read, never changed. Your edits are saved inside the app and come back when you reopen a folder.

Press **⌘/** in the app for every keyboard shortcut.

## Install

Needs macOS 13 Ventura or later, on Apple silicon or Intel.

### Download

1. Download `scan.edit-<version>.zip` from the [latest release](../../releases/latest) and unzip it.
2. Drag **scan.edit** into your Applications folder.
3. Open it the first time. The app isn't notarised by Apple, so macOS will say it can't check it:
   - **macOS 15 Sequoia and later:** click Done. Then go to System Settings › Privacy & Security, scroll down to "scan.edit was blocked", click **Open Anyway** and confirm.
   - **macOS 13–14:** right-click the app, choose **Open**, then **Open** again.

   You only need to do this once. If you'd rather use Terminal, this does the same:

   ```bash
   xattr -dr com.apple.quarantine /Applications/scan.edit.app
   ```

### Build it yourself

You need Apple's free Command Line Tools (`xcode-select --install`). Then:

```bash
git clone https://github.com/Coohullin/scan-edit.git scan.edit
```

```bash
cd scan.edit && ./install.sh
```

This builds the app from source and puts it in `~/Applications`. A Mac that built the app itself has nothing to unblock.

## The optional Claude assistant

The **Assistant** section can ask Claude to suggest slider values for a photo. It suggests settings only and never edits pixels, and you can undo every suggestion in one step. It is entirely optional, and the app works fully without it. There are two ways to connect it, chosen in Settings (⌘,):

- **Claude Code, with your Claude account.** The app writes a small preview of the photo (about 1000 px), its settings and a histogram to `~/Documents/scan.edit/claude-link`. Then you ask [Claude Code](https://claude.com/claude-code) yourself: *"Answer the scan.edit request in ~/Documents/scan.edit/claude-link"*. The suggestion appears in the app as soon as Claude Code has written it. The app never runs Claude Code for you or uses your Claude account itself.
- **An Anthropic API key.** It is stored in your macOS Keychain and sent only to `api.anthropic.com`. Anthropic charges you per photo; the cost is shown in Settings.

Nothing else leaves your Mac.

## For developers

| Path | What it is |
|---|---|
| `index.html` | The whole editor: interface, WebGL2 image pipeline, export. |
| `app/main.swift` | The native shell. It hosts the editor in a window and provides menus, open/save dialogs, file access, metadata-preserving JPEG writing, Keychain, and the Claude link. |
| `app/build.sh` | Builds a universal `app/build/scan.edit.app`; add `--install` to copy it to `~/Applications`. |
| `scripts/package.sh` | Makes `dist/scan.edit-<version>.zip` for a GitHub release. |
| `app/icon/draw.swift` | Draws the app icon (`AppIcon.icns`). |
| `VERSION` | The version number used by the build. |

To make a release:
1. Update `VERSION`.
2. Run `scripts/package.sh`.
3. Attach the zip to a new GitHub release.

An optional, untracked `app/local.config` can override `BUNDLE_ID` for your own builds. The bundle ID decides where macOS keeps the app's saved edits, so changing it starts with a clean slate.

## Licence

[MIT](LICENSE)
