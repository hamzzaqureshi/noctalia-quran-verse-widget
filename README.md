# Noctalia Quran Verse Widget

A daily Quran verse desktop widget for the [Noctalia](https://noctalia.dev) Wayland shell. It displays the English Hilali-Khan translation, caches verses locally, tracks viewing history, and includes a floating search panel.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Noctalia API](https://img.shields.io/badge/Noctalia%20API-v24-emerald.svg)](plugin.toml)
[![Translation](https://img.shields.io/badge/Translation-Hilali--Khan-purple.svg)](https://quran.com)
[![Lint](https://img.shields.io/badge/Lint-0%20errors-brightgreen.svg)](plugin.toml)

---

## Overview

Noctalia Quran Verse shows one scheduled Quran verse each day on your Linux desktop. It uses the English translation by Dr. Muhammad Taqi-ud-Din al-Hilali and Dr. Muhammad Muhsin Khan.

The widget stays inside a fixed 420x260 px card. It updates at midnight, caches verses to disk for offline use, and lets you browse history or search any Surah and Ayah.

![Noctalia Quran Verse Desktop Widget Preview (Dark)](assets/preview-dark.png)
![Noctalia Quran Verse Desktop Widget Preview (Light)](assets/preview-light.png)

---

## Key Features

- **Hilali-Khan Translation**: Fetches verses from the Quran.com API (resource ID 203) and falls back to QuranEnc.
- **Calendar Verse Sequence**: Maps each day of the year to one ayah across all 6,236 verses.
- **History Navigation**: Steps back and forward through up to 50 viewed verses and persists history across restarts.
- **Random Verse Prefetch**: Keeps two random verses ready in memory for instant refresh clicks.
- **Quran Search Panel**: Searches by `Surah:Ayah`, ayah ranges (`fatiha 3-5`), fuzzy Surah names, 114-Surah browsing, or keywords.
- **Multi-Verse Ranges**: Loads continuous passages up to 20 ayahs with each verse on its own line.
- **Offline Cache**: Saves the daily verse, history, recent picks, and up to 80 cached verses locally.
- **Typography Cleanup**: Strips HTML tags, footnote superscripts, and extra quotes while keeping Arabic honorific calligraphy (`صلى الله عليه وسلم`).
- **Fixed Card Layout**: Adapts long Surah titles and wraps text cleanly inside a 420x260 px scrollable card.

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
| **Refresh Icon** | Click button | Shows a random verse from the prefetch pool |
| **Back to Today** | Click button | Returns to the scheduled daily verse |
| **Open Button** | Click button | Opens the verse on Quran.com with `xdg-open` |

---

## Installation

### Prerequisites

- [Noctalia](https://noctalia.dev) 5.0.0 or higher
- A Wayland compositor that Noctalia supports (Niri, Hyprland, Sway, River, or DWL)
- `xdg-open` (optional, used by the Open button)

### Automatic Installation

Clone the repository and run the installer:

```bash
git clone https://github.com/hamzzaqureshi/noctalia-quran-verse-widget.git
cd noctalia-quran-verse-widget
./install.sh -y
```

The script reads metadata from `plugin.toml`, copies the plugin into `~/.local/share/noctalia/sources/local-plugins/quran-verse`, registers the catalog entry, enables the plugin, and opens the layout editor.

### Manual Installation

1. Create the local plugins directory:
   ```bash
   mkdir -p ~/.local/share/noctalia/sources/local-plugins/quran-verse
   ```

2. Copy this repository into that directory:
   ```bash
   cp -r . ~/.local/share/noctalia/sources/local-plugins/quran-verse/
   ```

3. Add the plugin entry to `~/.local/share/noctalia/sources/local-plugins/catalog.toml`:
   ```toml
   [[plugin]]
   id = "hamzzaqureshi/quran-verse"
   name = "Quran Verse"
   version = "1.1.0"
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

The plugin splits into two Noctalia entry points that share `quran_core.luau` and communicate through `noctalia.state`:

```mermaid
flowchart TD
    A[Desktop Widget: main.luau] -->|Toggle Panel| B[Search Panel: search_panel.luau]
    B -->|Parse Query| C[Core Module: quran_core.luau]
    C -->|Direct Ref or Surah| D[Quran.com v4 / QuranEnc]
    C -->|Keyword Search| E[Quran.com Search API]
    B -->|Publish selectedVerse| F[noctalia.state]
    F -->|Watch Update| A
    A -->|Push Entry| G[Session History Stack]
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
│   ├── desktop-dark.png    # Dark mode desktop context preview
│   ├── desktop-light.png   # Light mode desktop context preview
│   ├── preview-dark.png    # Dark mode widget preview screenshot
│   └── preview-light.png   # Light mode widget preview screenshot
├── install.sh              # Automated installer
├── main.luau               # Desktop widget UI and lifecycle
├── plugin.toml             # Noctalia plugin manifest
├── quran_core.luau         # Shared catalog, history stack, query parser, and API helpers
├── search_panel.luau       # Floating search panel UI and controller
├── tests/
│   └── test_edge_cases.lua # Unit test suite
├── thumbnail.webp          # Catalog presentation card
└── uninstall.sh            # Clean uninstallation script
```

---

## Verification and Testing

Lint the manifest and Luau entries:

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

The script disables the plugin, deletes `~/.local/share/noctalia/sources/local-plugins/quran-verse`, and removes the empty local source.

---

## License

This project uses the [MIT License](LICENSE).

Scripture text and translations belong to their respective publishers. Dr. Muhammad Taqi-ud-Din al-Hilali and Dr. Muhammad Muhsin Khan authored the English translation. [Quran.com](https://quran.com) and [QuranEnc.com](https://quranenc.com) provide the APIs.
