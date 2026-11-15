# Interfold

<p align="center">
  <img src="Interfold/Resources/Assets.xcassets/AppIcon.appiconset/icon_512x512.png" width="128" height="128" alt="Interfold icon" />
</p>

<p align="center">
  <strong>A calm macOS gallery for a folder and all its subfolders.</strong><br />
  Images, GIF, and video — one scrollable grid, a focused viewer, and light effects.
</p>

<p align="center">
  <a href="https://github.com/Veevtamm/Interfold/releases/latest"><img src="https://img.shields.io/github/v/release/Veevtamm/Interfold?label=release" alt="Latest release" /></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-black" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/SwiftUI-native-black" alt="SwiftUI" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-black" alt="MIT License" /></a>
</p>

<p align="center">
  <a href="https://github.com/Veevtamm/Interfold/releases/latest"><strong>Download DMG</strong></a>
  ·
  <a href="#run-from-source">Run from source</a>
  ·
  <a href="#keyboard-shortcuts">Shortcuts</a>
</p>

<p align="center">
  <img src="docs/screenshots/gallery.png" alt="Interfold gallery" width="900" />
</p>

---

## What it does

Interfold treats a directory tree as one gallery. Open a folder, browse everything inside, open a viewer, and optionally import from the clipboard or a public social link.

- **Gallery** — square grid, 4–12 columns, light / dark theme  
- **Viewer** — pan & zoom, GIF / video playback, Reveal in Finder, Google Lens, copy  
- **Effects** — Image Dithering and Halftone Dots with live Metal preview; save as new or replace  
- **Import** — clipboard media or public links (Instagram, X, Threads, Pinterest, Tumblr, Telegram)  
- **Search & sort** — filename search; sort by folder, name, date, type, or random  

## Inspiration

The original idea comes from **[FFFFinder](https://repponen.com/work)** by [Anton Repponen](https://repponen.com) — a native macOS app that takes a folder (and its subfolders) and shows all images and videos in one visual grid, without building a separate library.

His [video](https://www.youtube.com/watch?v=sMUVKn9jMQ0) / [write-up](https://index.repponen.com/p/ffffinder-i-decided-to-make-my-own) was the spark. Interfold is my own rebuild: different UI, plus social import, viewer effects, and other pieces I wanted for myself. Short note about that: [@overcreator](https://t.me/overcreator/4).

## Download

1. Get the latest **[Interfold.dmg](https://github.com/Veevtamm/Interfold/releases/latest)**  
2. Open the DMG and drag **Interfold** into **Applications**  
3. First launch: if macOS blocks the app, **right-click → Open**  

Builds are currently **unsigned** (no Developer ID / notarization yet).

In the app: **Settings → click the version** to check GitHub Releases for updates.

## Requirements

- macOS **13** (Ventura) or later  
- Apple Silicon or Intel  

## Keyboard shortcuts

| Key | Action |
|-----|--------|
| `⌘O` | Open folder |
| `F` | Search |
| `G` | Gallery settings (grid / sort) |
| `T` | Toggle theme |
| `H` | Hide / show interface |
| `S` | Sounds on / off |
| `A` | Autoplay on / off |
| `1`–`4` | Sort: Folders / Name / Date / Type |
| `R` | Random sort (press again to reshuffle) |
| `Tab` | Toggle sort order Asc / Desc |
| `–` / `+` | Fewer / more columns |
| `⌘V` | Paste link or clipboard media |
| `⌘D` | Image Dithering |
| `⌘H` | Halftone Dots |
| `Space` | Play / pause GIF or video (Viewer) |
| `←` / `→` | Previous / next (among visible items) |
| `Esc` | Close panel / dismiss |

## Run from source

1. Install [Xcode](https://developer.apple.com/xcode/) (14+ toolchain is fine)  
2. If needed: `sudo xcodebuild -license accept`  
3. Open `Interfold.xcodeproj`  
4. Run (**⌘R**)  
5. **File → Open Folder…** (**⌘O**) or drop a folder onto the window  

Optional: regenerate the Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen) from `project.yml`.

## Build a DMG locally

```bash
./scripts/make-dmg.sh
```

Output: `dist/Interfold.dmg` (unsigned).

## Publish a release

Public home: **[github.com/Veevtamm/Interfold](https://github.com/Veevtamm/Interfold)**  
(Development history stays in a private repo; this tree is synced as clean snapshots.)

Needs [GitHub CLI](https://cli.github.com) (`gh auth login`).

1. Bump `CFBundleShortVersionString` and `CFBundleVersion` in `Interfold/Info.plist`  
2. Sync to the public repo:

```bash
./scripts/sync-public.sh
```

3. Publish the DMG:

```bash
./scripts/release.sh
```

This builds the DMG and creates a GitHub Release (`v` + version) with `Interfold.dmg` attached.

## Stack

| Layer | Choice |
|-------|--------|
| UI | SwiftUI (macOS 13+) |
| Video | AVFoundation / AVKit |
| Images / GIF | ImageIO, Core Graphics |
| Effects | Metal |
| Project | Xcode / optional XcodeGen |
| UI font | [Geist Mono](https://vercel.com/font) Regular (OFL) |

Native Mac app — no Electron / Tauri.

## Layout

```
Interfold/
  App/          # entry, window, keyboard routing
  Models/       # tokens, media types, chrome panels
  Services/     # scan, thumbs, import, effects, updates
  ViewModels/   # session, gallery index, effects workspace
  Views/        # Gallery, Viewer, shared chrome
  Resources/    # icons, fonts, sounds
```

Agent-oriented architecture notes live in [`AGENTS.md`](AGENTS.md).

## Import notes

Public posts only for social import. Private / Close Friends / protected accounts and `t.me/c` chats are out of scope. Some networks may need a VPN depending on your location.

## License

[MIT](LICENSE) © Mikhail Matveev (Veevtamm)

The UI font **Geist Mono** is bundled under the [SIL Open Font License 1.1](Interfold/Resources/Fonts/GeistMono-OFL.txt).
