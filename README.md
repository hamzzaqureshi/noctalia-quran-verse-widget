# Noctalia Quran Verse Widget

> Daily Quran verse widget for the [Noctalia](https://noctalia.dev) Wayland shell, with the English Hilali-Khan translation, local offline cache, session history, and a search panel.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Noctalia API](https://img.shields.io/badge/Noctalia%20API-v24-emerald.svg)](plugin.toml)
[![Translation](https://img.shields.io/badge/Translation-Hilali--Khan-purple.svg)](https://quran.com)
[![Lint](https://img.shields.io/badge/Lint-0%20errors-brightgreen.svg)](plugin.toml)

## Overview

This widget shows one scheduled Quran verse each day on your Linux desktop. It uses the English translation by Dr. Muhammad Taqi-ud-Din al-Hilali and Dr. Muhammad Muhsin Khan.

The card stays fixed at 420x260 px and adapts to long Surah titles with scrollable text. It updates at midnight, saves verses to disk for offline reading, and lets you step through history or search any verse.

![Widget preview in dark theme](assets/preview-dark.png)
![Widget preview in light theme](assets/preview-light.png)

## Features

- Fetches the Hilali-Khan translation from the Quran.com API (resource ID 203) and falls back to QuranEnc when needed.
- Maps each day deterministically across all 6,236 verses so consecutive days visit different Surahs.
- Tracks up to 50 viewed verses in session history and restores that history after restarts.
- Keeps two random verses ready in memory so refresh clicks respond right away.
- Searches by `Surah:Ayah`, ayah ranges (`fatiha 3-5`), fuzzy Surah names, the 114-Surah index, or keywords.
- Loads continuous passages up to 20 ayahs with each verse on its own line.
- Caches the daily verse, history, recent picks, and up to 80 verses on disk for offline use.
- Strips HTML tags, footnote superscripts, and extra quotes while keeping Arabic honorific calligraphy (`صلى الله عليه وسلم`).
- Clamps search queries to 200 bytes and checks `https://quran.com` URLs before `xdg-open` runs.
- Splits core logic into five modules under `lib/` behind the `quran_core.luau` facade.

## Desktop previews

The widget follows Noctalia's native dark and light themes.

### Dark mode

![Desktop preview in dark mode](assets/desktop-dark.png)

### Light mode

![Desktop preview in light mode](assets/desktop-light.png)

## Controls

| Control | Action | Result |
| :--- | :--- | :--- |
| Verse body | Click text | Copies verse text with Surah name and Ayah reference |
| Back icon | Click button | Returns to the previous verse in session history |
| Next icon | Click button | Moves forward in history, or loads a random verse at the end |
| Search icon | Click button | Opens the floating Quran Search panel |
| Copy icon | Click button | Copies verse text with Surah name and Ayah reference |
| Refresh icon | Click button | Shows a random verse from the prefetch pool |
| Back to Today | Click button | Returns to the scheduled daily verse |
| Open button | Click button | Opens the verse on Quran.com with `xdg-open` |

## Installation

### Prerequisites

- [Noctalia](https://noctalia.dev) 5.0.0 or higher
- A Wayland compositor supported by Noctalia (Niri, Hyprland, Sway, River, or DWL)
- `xdg-open` (optional, opens verses on Quran.com)

### Automatic installation

Clone the repository and run the installer:

```bash
git clone https://github.com/hamzzaqureshi/noctalia-quran-verse-widget.git
cd noctalia-quran-verse-widget
./install.sh -y
```

The script reads `plugin.toml` and copies release assets into `~/.local/share/noctalia/sources/local-plugins/quran-verse`. It then updates `catalog.toml`, enables the plugin, and opens the layout editor. If the target folder contains `.git`, the installer keeps `.git` and replaces only managed plugin files.

### Manual installation

1. Create the local plugins directory:

   ```bash
   mkdir -p ~/.local/share/noctalia/sources/local-plugins/quran-verse
   ```

2. Copy the release assets into that directory:

   ```bash
   cp -a plugin.toml main.luau search_panel.luau quran_core.luau lib assets tests thumbnail.webp LICENSE README.md install.sh uninstall.sh ~/.local/share/noctalia/sources/local-plugins/quran-verse/
   ```

3. Add the plugin entry to `~/.local/share/noctalia/sources/local-plugins/catalog.toml`:

   ```toml
   [[plugin]]
   id = "hamzzaqureshi/quran-verse"
   name = "Quran Verse"
   version = "1.2.0"
   author = "hamzzaqureshi"
   license = "MIT"
   icon = "book"
   description = "Daily Quran verse desktop widget with Hilali-Khan translation, history navigation, and floating search panel for Noctalia."
   plugin_api = 24
   tags = ["desktop", "language", "time", "utility"]
   ```

4. Register the source and enable the plugin:

   ```bash
   noctalia msg plugins source add local-plugins path ~/.local/share/noctalia/sources/local-plugins
   noctalia msg plugins enable hamzzaqureshi/quran-verse
   ```

5. Place the widget on your desktop:

   ```bash
   noctalia msg desktop-widgets-toggle-edit
   ```

## Architecture

The plugin has two Noctalia entry points: `main.luau` and `search_panel.luau`. Both entry points load `quran_core.luau` and exchange verse updates through `noctalia.state`.

Only `quran_core.luau` calls `require()` on the five modules under `lib/`. Those modules receive shared dependencies through `init()` calls so Luau and Lua 5.5 resolve paths cleanly.

```mermaid
flowchart TD
    Widget["Desktop widget (main.luau)"] -->|Toggle panel| Panel["Search panel (search_panel.luau)"]
    Panel -->|Publish selection| State["noctalia.state"]
    State -->|Watch updates| Widget
    Widget -->|Call helpers| Core["Core facade (quran_core.luau)"]
    Panel -->|Call helpers| Core
    Core --> Catalog["lib/catalog.luau"]
    Core --> Text["lib/text.luau"]
    Core --> Query["lib/query.luau"]
    Core --> Storage["lib/storage.luau"]
    Core --> Api["lib/api.luau"]
    Storage -->|Read and write JSON| Disk["Plugin data directory"]
    Api -->|Fetch verse and chapter| QuranCom["Quran.com v4 and QuranEnc"]
    Api -->|Keyword search| SearchApi["Quran.com Search API"]
```

### Directory structure

```text
noctalia-quran-verse-widget/
├── .gitignore              # Git ignore patterns
├── .luaurc                 # Luau type checker configuration
├── .stylua.toml            # StyLua formatting configuration
├── LICENSE                 # MIT License
├── README.md               # Project documentation
├── assets/
│   ├── desktop-dark.png    # Dark desktop context screenshot
│   ├── desktop-light.png   # Light desktop context screenshot
│   ├── preview-dark.png    # Dark widget preview screenshot
│   └── preview-light.png   # Light widget preview screenshot
├── install.sh              # Automated catalog installer
├── lib/
│   ├── api.luau            # Quran.com v4 and QuranEnc API client
│   ├── catalog.luau        # Surah catalog, constants, and verse selectors
│   ├── query.luau          # Query clamping, fuzzy matching, and ref parser
│   ├── storage.luau        # History stack, local search, and JSON storage
│   └── text.luau           # Text cleanup, URL safety check, and formatters
├── main.luau               # Desktop widget UI and lifecycle
├── plugin.toml             # Noctalia plugin manifest (v1.2.0)
├── quran_core.luau         # Core facade over lib/ modules
├── search_panel.luau       # Floating search panel UI and controller
├── tests/
│   └── test_edge_cases.lua # Unit test suite
├── thumbnail.webp          # Catalog presentation card
└── uninstall.sh            # Clean uninstallation script
```

## Verification and testing

Lint the manifest and Luau files:

```bash
noctalia plugins lint .
```

Expected output:

```text
hamzzaqureshi/quran-verse
  ok

0 errors, 0 warnings
```

Run the unit tests:

```bash
lua tests/test_edge_cases.lua
```

Expected output:

```text
All edge case unit tests PASSED
```

## Uninstallation

Run the uninstaller to remove the widget from Noctalia:

```bash
./uninstall.sh
```

The script disables the plugin, removes `~/.local/share/noctalia/sources/local-plugins/quran-verse`, and cleans up the empty local source.

## License

This project uses the [MIT License](LICENSE).

Scripture text and translations belong to their respective publishers. Dr. Muhammad Taqi-ud-Din al-Hilali and Dr. Muhammad Muhsin Khan authored the English translation. [Quran.com](https://quran.com) and [QuranEnc.com](https://quranenc.com) provide the APIs.
