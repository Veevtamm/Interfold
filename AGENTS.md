# Interfold — AGENTS.md

macOS-приложение для просмотра медиа в папке и подпапках как единой галереи.

## Стек

| Слой | Выбор |
|------|--------|
| UI | SwiftUI (macOS 13+) |
| Видео | AVFoundation / AVKit (`AVPlayerView` в Viewer) |
| Изображения / GIF | ImageIO, Core Graphics |
| Проект | Xcode / XcodeGen (`project.yml`) |
| Шрифт UI | Geist Mono Regular (OFL), бандл в `Interfold/Resources/Fonts/` |

Не веб: без Electron/Tauri.

## Дизайн

Figma = source of truth. Интерфейс рисует сам — не изобретать chrome и продуктный UI вне макета. Шапку/chrome сверять с Figma (в т.ч. top offset); title bar не должен «просаживать» контент.

| Экран | Node |
|-------|------|
| Gallery | `4546:4` |
| App settings | `4606:5368` / Settings `4626:482` / Light+Dark `4655:670`+`4654:245` |
| Gallery settings | Sorting `54:962` / Order `4688:127` / legacy `4606:5605` |
| Search | `4606:5842` |
| Add link | `4666:498` / Looking up `4666:642` / results `4666:751` |
| Add clipboard | `4665:219` |
| Viewer | `4606:6321` |
| Viewer Options | `4606:24547` |
| Effects list | `84:702` |
| Image Dithering settings | `84:845` |
| Halftone Dots settings | Paper props on Effect controls (no dedicated Figma yet) |
| App icon | Light `4606:5121` / Dark `4624:222` |
| First open | `4573:5290` |
| Drop overlay | `4624:183` |
| Video marker | `4668:952` / `4656:939` |

Сетка: колонки 4…12 (default 10), margin 12, gutter 24; ячейки квадратные, media fit (contain). Скроллбар галереи скрыт: `.scrollIndicators(.never)`.

**Тема:** light (default) / dark — UI сам, код только `AppSession.setTheme`. Light: bg `#e7e7e6`, chrome `#f3f3f2`, текст `#2b2b2b`, selected `#2b2b2b`+`#f3f3f2`, hover `#e2e2e1`, muted `#dadad9`. Dark: bg `#383837`, chrome `#2b2b2b`, текст `#f3f3f2`, selected `#f3f3f2`+`#2b2b2b`, hover `#3e3e3e`, muted `#444443`. Selected+hover: opposite quiet (`chromeSelectedHoverFill` / `chromeInteractiveFill`).

**Motion:** `DesignTokens.easeOut` / `easeInOut`; press scale `0.97`; panels `chromePanel`; Path→menu morph (`pathMenu`); Add slot morph (`matchedGeometryEffect` + `pathMorphDuration`); Tab (Order) / H (Interface) / Escape / ⌘V — `withoutAnimation`; gallery/thumbs full opacity (no reveal fade); import exit fade.

## Запуск

```bash
sudo xcodebuild -license accept   # если нужно
open Interfold.xcodeproj          # ⌘R Run, ⌘O Open Folder
```

`project.yml` — для XcodeGen (опционально). DMG: `./scripts/make-dmg.sh` → `dist/Interfold.dmg`. Публичный репо: [`Veevtamm/Interfold`](https://github.com/Veevtamm/Interfold) (чистые снапшоты: `./scripts/sync-public.sh`). Релиз: bump в `Interfold/Info.plist` → sync → `./scripts/release.sh` (нужен `gh`). Downloads: [Releases](https://github.com/Veevtamm/Interfold/releases). `AppUpdateChecker` смотрит туда же (клик по версии в App settings).

## Структура

```
Interfold/
  App/ Models/ Services/ ViewModels/ Views/ Resources/
```

Шрифт: Geist Mono Regular → бандл `GeistMono-Regular.otf` + `GeistMono-OFL.txt` (SIL OFL 1.1). Стили: L 22/26, M 14/16, Credits 10/16, Counter 12/12.

## Медиа MVP

- Изображения: jpg, jpeg, png, heic, heif, webp, tiff, bmp
- GIF (анимация в галерее и Viewer)
- Видео: mp4, mov, m4v (галерея: mute, первые 10 с; Viewer: системный плеер)

## Chrome & panels

Окно: `.hiddenTitleBar`; traffic lights leading `12`, top `24`. Gallery chrome: Path leading `86` (fullscreen → `12`), Add/Search/Grid trailing (gap 12; Search F / Grid G), Settings bottom-leading — `ChromeShellButton` 40×40; chrome top `12`. Панели взаимоисключающие: `ChromePanel?` / `openPanel`. Overlays + keyboard — `galleryChromeLayer` / `AppKeyboardRouting`.

- **App settings** (`AppSettingsPanel`): панель над gear; `AppSession`: `autoplayEnabled` (default off), `chromeVisible`, `theme`, `soundsEnabled` (default on); строки: Theme: Light|Dark / Hide interface / Sounds / Autoplay; шорткаты T / H / S / A — key codes в `AppKeyboardRouting` (буквы ANSI); Hide interface и Theme — action (без selected); Autoplay/Sounds — selected = on; `UserPreferencesStore` — theme, sounds, autoplay, chrome, `columnCount`, `sortMode`, `sortOrder`. Footer version click → `AppUpdateChecker` (GitHub Releases). При `autoplayEnabled == false` hover gif/video — video-marker (центр 40×40, SF `play`). При Autoplay on — `GalleryPlaybackCoordinator`: бюджет слотов `16 @ 4 cols → 8 @ 12 cols`; hover приоритетнее (вытесняет ambient).
- **Gallery settings** (`GallerySettingsPanel` / `GridSizeSlider`): width 196; Grid 4…12 (slider Figma `84:1387`: idle = progress chip only; hover = quiet unfilled track + selected progress; 9 vertical ticks, drag-bar) + Sorting Figma `54:962` («Sorting by:» + Folders/Name/Date/Type/Random; `GallerySortMode`: folder/name/date/type = 1–4, random = **R** + leading `shuffle`; повторный R — новый shuffle; PDF вне MVP) + Order «Change order» + leading `arrow.up.arrow.down` (action без selected; `GallerySortOrder` default Desc, Tab; Figma `4688:127`); gap icon/label/counter = 10; открытие панели — G.
- **Search** (`GallerySearchField`): 284×40; text at (12, 12) × 16 (M 14/16), no placeholder; по `fileName`; открытие — F. В Viewer поиска нет; ←/→ среди `visibleItems`.
- **Add / Import** (`GalleryImportPanel` / `ImportSession` / `SocialPostParser` / `ClipboardMediaReader`): `+` → clipboard + link; свой парсер без сторонних downloader; сначала parse, затем выборочное скачивание. Каждое открытие Add пишет в открытую папку (не последнюю Save); чип папки — только на эту сессию. Header download/clipboard (`52:229` / `53:289`): «Select items» + count. ⌘V: соц-ссылка → link+parse, иначе clipboard media. Link field — same 40×16 geometry as Search, no placeholder. Instagram — предпочитать JPG/оригиналы (WebP → конвертировать). Имена link — `author-n.ext`; clipboard image → `Image1.png`. Превью GIF/видео в результатах: hover, mute, первые 10 с (как галерея).
- **Path menu** (`4606:6206`): morph из Path chip; max width `324` (длинные имена — truncate); до 12 recent; ✕ удаляет из `recentFolders` (`BookmarkStore`).
- **Cell options:** right-click → `ViewerOptionsPanel` (Reveal in Finder / Google Lens / Copy via `MediaActions`).
- **Viewer:** Path + Back, filename center, Effects (`camera.filters` → list `84:702` / dither `84:845` / Halftone Dots); Options — Z original size (image/GIF), pan/zoom, F Finder, G Google Lens, ⌘C copy; Space — play/pause GIF/video; media inset 64/12; video poster + `theme.background`.
- **Effects / Image Dithering / Halftone Dots:** panel width 324; list «Image Dithering» + ⌘D, «Halftone Dots» + ⌘H; select → list shell morphs to selected chip (`effectsMorphDuration` 0.22 easeInOut), then settings scale-in from top (`chromePanel` + `effectsSettingsRevealDuration` 0.18 ease-out); ✕: opacity exit then morph back; ⌘D/⌘H — `withoutAnimation`. Shared Effect controls (`EffectSettingsControls` / `EffectOptionSlider`); live preview: display-res Metal (async, frame-drop) + proportional fit; Save as new (`arrow.down.to.line`) / Replace (`arrow.2.squarepath`) + quiet rescan (`-dithered` / `-halftone` suffix); Escape / Effects ✕ / chip ✕ → list clears preview. Dither Figma `85:754`: Type expandable (`85:957`), Size 1…20 / Color steps 1…7 (chip hugs title), Original colors / Inverted, colour-selector (`86:1009`) Front/Back/Highlight when originalColors off; defaults type `8x8` / size `2` / steps `2` / originalColors **on** / Front `#FFFFFF` · Back `#000000` · Highlight `#FFFFFF`; Size is screen-space. Halftone (Paper): type `gooey` / grid `hex` / size `0.5` / radius `1.25` / contrast `0.4` / grainMixer·Overlay `0.2` / grainSize `0.5` / originalColors **off** / Front `#2B2B2B` · Back `#F2F1E8`; Type + Grid expandables, continuous sliders, Front/Back when originalColors off.
- **First open:** `FirstOpenOverlay`; только Settings; Add/Search/Grid скрыты. Drop → `openDroppedURLs`. Drag над открытой папкой → `DropFolderOverlay`.
- **App icon:** растр PNG в `AppIcon.appiconset` (не SVG); полный непрозрачный квадрат.

Selected chrome (gear / Search / Add-link): hover → xmark (blur+opacity); quiet fill = hover.

## Sounds

`UISoundPlayer` (`chrome-hover` / `chrome-press`; `volumeCeiling` `0.3`); `KeyBeepGuard`; hover на chrome/ячейках при `soundsEnabled`; шорткаты — hover через `AppKeyboardRouting` (без двойного play); Viewer nav + Escape/dismiss → hover.

## Import scope

Публичные: Instagram, X, Threads, Pinterest, Tumblr, Telegram. Private / Close Friends / protected / t.me/c вне scope; Instagram/X/Threads с части сетей — VPN. Telegram: короткие ролики с `src` ок; крупные альбомные часто без downloadable `src` (Bot API вне scope). Dispatch — `SocialMediaExtracting` в `SocialPostParser`.

## Index & thumbs

`MediaIndexStore` (Application Support `Interfold/Indexes/`) — reopen из снимка, тихий rescan, swap по fingerprint. Prefetch thumbs ~`columns×8`. Кэш: path|size|mtime (`Thumbnails/v2`). Холодный скан — partial paint после 64 файлов + чип Scanning. Открытая папка: `FolderChangeWatcher` (FSEvents + debounce; flush при activate) → тихий rescan при внешних add/remove.

## Figma MCP

Desktop (`user-Figma Desktop`) — read; запись — remote `plugin-figma-figma` (`use_figma`, `upload_assets`).
