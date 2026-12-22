# Noctalia Quran Verse Widget

A daily Quran verse widget for the [Noctalia](https://noctalia.dev) Wayland shell. It displays the English Hilali-Khan translation, caches verses locally, tracks history, and provides a search panel.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Noctalia API](https://img.shields.io/badge/Noctalia%20API-v24-emerald.svg)](plugin.toml)
[![Translation](https://img.shields.io/badge/Translation-Hilali--Khan-purple.svg)](https://quran.com)
[![Lint](https://img.shields.io/badge/Lint-0%20errors-brightgreen.svg)](plugin.toml)

---

## Overview

This widget displays one scheduled Quran verse each day on your Linux desktop. It uses the English translation by Dr. Muhammad Taqi-ud-Din al-Hilali and Dr. Muhammad Muhsin Khan.

The widget stays inside a fixed 420x260 px card. It updates at midnight, saves verses to disk for offline use, and lets you browse history or search any verse.

![Noctalia Quran Verse Desktop Widget Preview (Dark)](assets/preview-dark.png)
![Noctalia Quran Verse Desktop Widget Preview (Light)](assets/preview-light.png)

---

## Key Features

- **Hilali-Khan Translation**: Fetches verses from the Quran.com API (resource ID 203) and falls back to QuranEnc.
- **Varied Daily Schedule**: Maps each day deterministically across all 6,236 verses so consecutive days visit different Surahs.
- **History Navigation**: Steps back and forward through up to 50 viewed verses and persists history across restarts.
- **Random Verse Prefetch**: Keeps two random verses ready in memory for instant refresh clicks.
- **Quran Search Panel**: Searches by `Surah:Ayah`, ayah ranges (`fatiha 3-5`), fuzzy Surah names, 114-Surah lists, or keywords.
- **Multi-Verse Ranges**: Loads continuous passages up to 20 ayahs with each verse on its own line.
- **Offline Cache**: Saves the daily verse, history, recent picks, and up to 80 cached verses locally.
- **Typography Cleanup**: Strips HTML tags, footnote superscripts, and extra quotes, and keeps Arabic honorific calligraphy (`صلى الله عليه وسلم`).
- **Input and Link Safety**: Clamps search queries to 200 bytes and validates `https://quran.com` links before `xdg-open` runs.
- **Modular Core Architecture**: Splits core logic across five modules under `lib/` behind the `quran_core.luau` facade.
- **Clean Catalog Installer**: Copies only release assets and preserves any existing `.git` repository inside the target folder.
- **Fixed Card Layout**: Adapts long Surah titles and wraps text inside a 420x260 px scrollable card.

---

## Desktop Showcase

The widget follows Noctalia's native dark and light themes:

### Dark Mode

![Desktop Screenshot (Dark)](assets/desktop-dark.png)

### Light Mode

![Desktop Screenshot (Light)](assets/desktop-light.png)

---

## Controls

| Control | Action | Result |
| :--- | :--- | :--- |
| **Verse Body** | Click text | Copies verse text with Surah name and Ayah reference |
| **Back Icon** | Click button | Returns to the previous verse in session history |
| **Next Icon** | Click button | Moves forward in history, or loads a random verse at the end |
| **Search Icon** | Click button | Opens the floating Quran Search panel |
| **Copy Icon** | Click button | Copies verse text with Surah name and Ayah reference |
| **Refresh Icon** | Click button | Displays a random verse from the prefetch pool |
| **Back to Today** | Click button | Returns to the scheduled daily verse |
| **Open Button** | Click button | Opens the verse on Quran.com with `xdg-open` |

---

## Installation

### Prerequisites

- [Noctalia](https://noctalia.dev) 5.0.0 or higher
- A Wayland compositor that Noctalia supports (Niri, Hyprland, Sway, River, or DWL)
- `xdg-open` (optional, opens verses on Quran.com)

### Automatic Installation

Clone the repository and run the installer:

```bash
git clone https://github.com/hamzzaqureshi/noctalia-quran-verse-widget.git
cd noctalia-quran-verse-widget
./install.sh -y
```

The script reads `plugin.toml`, copies release assets into `~/.local/share/noctalia/sources/local-plugins/quran-verse`, updates `catalog.toml`, enables the plugin, and opens the layout editor. If that target directory already contains `.git`, the installer preserves `.git` and replaces only managed plugin files.

### Manual Installation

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

---

## Technical Architecture

The plugin uses two Noctalia entry points (`main.luau` and `search_panel.luau`). Both entry points load `quran_core.luau` and pass updates through `noctalia.state`.

Only `quran_core.luau` calls `require()` on the five modules under `lib/`. Those modules receive shared dependencies through `init()` calls so Luau and Lua 5.5 resolve paths cleanly.

```mermaid
flowchart TD
    Widget["Desktop Widget: main.luau"] -->|Toggle Panel| Panel["Search Panel: search_panel.luau"]
    Panel -->|Publish Selection| State["noctalia.state"]
    State -->|Watch Updates| Widget
    Widget -->|Call Helpers| Core["Core Facade: quran_core.luau"]
    Panel -->|Call Helpers| Core
    Core --> Catalog["lib/catalog.luau"]
    Core --> Text["lib/text.luau"]
    Core --> Query["lib/query.luau"]
    Core --> Storage["lib/storage.luau"]
    Core --> Api["lib/api.luau"]
    Storage -->|Read and Write JSON| Disk["Plugin Data Directory"]
    Api -->|Direct Verse and Chapter| QuranCom["Quran.com v4 and QuranEnc"]
    Api -->|Keyword Search| SearchApi["Quran.com Search API"]
```

### Directory Structure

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

---

## Verification and Testing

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

---

## Uninstallation

Run the uninstaller to remove the widget from Noctalia:

```bash
./uninstall.sh
```

The script disables the plugin, removes `~/.local/share/noctalia/sources/local-plugins/quran-verse`, and cleans up the empty local source.

---

## License

This project uses the [MIT License](LICENSE).

Scripture text and translations belong to their respective publishers. Dr. Muhammad Taqi-ud-Din al-Hilali and Dr. Muhammad Muhsin Khan authored the English translation. [Quran.com](https://quran.com) and [QuranEnc.com](https://quranenc.com) provide the APIs.
