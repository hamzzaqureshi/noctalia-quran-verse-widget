# Noctalia Quran Verse Widget

A daily Quran verse desktop widget for the [Noctalia](https://noctalia.dev) Wayland desktop shell, featuring the English Hilali-Khan translation, local offline caching, and random verse exploration.

[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![Noctalia API](https://img.shields.io/badge/Noctalia%20API-v24-emerald.svg)](plugin.toml)
[![Translation](https://img.shields.io/badge/Translation-Hilali--Khan-purple.svg)](https://quran.com)
[![Lint](https://img.shields.io/badge/Lint-0%20errors-brightgreen.svg)](plugin.toml)

---

## Overview

Noctalia Quran Verse displays a scheduled daily verse from the Quran paired with the English translation by Dr. Muhammad Taqi-ud-Din al-Hilali and Dr. Muhammad Muhsin Khan directly on your Linux desktop.

The widget runs inside a fixed 420×260 card, updates at midnight, falls back to local storage when you are offline, and provides one-click citation exports for sharing and research.

![Noctalia Quran Verse Desktop Widget Preview](assets/preview.png)

---

## Key Features

- **Hilali-Khan Translation**: Reads translation data directly from the Quran.com API (resource ID 203) with failover to QuranEnc.
- **Synchronized Calendar Sequence**: Maps each day of the year to a distinct ayah across all 6,236 verses of the Quran.
- **Instant Random Ayah**: Pick random verses from all 114 Surahs with an in-memory prefetch queue, plus a "Back to Today" button to return to the daily schedule.
- **Offline Caching**: Caches retrieved verses to local disk (`verse.json`) and includes an in-memory fallback (Surah Al-Fatihah 1:1) for offline first runs.
- **Typography Sanitization**: Strips HTML tags, footnote superscripts, and misplaced quotation marks while preserving Arabic honorific calligraphy (`صلى الله عليه وسلم`).
- **Fixed Boundary Layout**: Uses a Luau scroll area that stays strictly within 420×260 px even for long passages such as Ayat al-Dayn (2:282).
- **Clipboard Citations**: Copy cleanly formatted quotes (`"..." — Surah Sad 38:88 · Hilali-Khan`) or direct Quran.com links.
- **Low Footprint**: Uses a 30-second idle poll interval with minimal CPU and memory usage.

---

## Desktop Showcase

The widget matches Noctalia's native visual styling across dark and light palettes:

![Desktop Screenshot](assets/desktop.png)

---

## Controls

| Control | Action | Result |
| :--- | :--- | :--- |
| **Verse Body** | Click text | Copies verse text with Surah name and Ayah reference |
| **Copy Icon** | Click button | Copies verse text with Surah name and Ayah reference |
| **Share Icon** | Click button | Copies formatted quote with Surah name, Ayah, translation credit, and web URL |
| **Refresh Icon** | Click button | Displays a random verse immediately from the prefetch pool |
| **Back to Today** | Click button | Returns to the scheduled daily verse |
| **Open Button** | Click button | Opens the verse in your default browser via `xdg-open` |

---

## Installation

### Prerequisites

- [Noctalia](https://noctalia.dev) (version 5.0.0 or higher)
- A Wayland compositor supported by Noctalia (Niri, Hyprland, Sway, River, or DWL)
- `xdg-open` (optional, used by the "Open" in browser button)

### Automatic Installation

Clone the repository and run the installer:

```bash
git clone https://github.com/hamzzaqureshi/noctalia-quran-verse-widget.git
cd noctalia-quran-verse-widget
./install.sh -y
```

The script copies the widget files into Noctalia's official local plugins source directory (`~/.local/share/noctalia/sources/local-plugins/quran-verse`), registers the catalog entry, enables the plugin, and opens the layout editor.

### Manual Installation

If you prefer installing manually without running the install script:

1. Create Noctalia's local plugins directory:
   ```bash
   mkdir -p ~/.local/share/noctalia/sources/local-plugins/quran-verse
   ```

2. Copy this repository into that directory:
   ```bash
   cp -r . ~/.local/share/noctalia/sources/local-plugins/quran-verse/
   ```

3. Register the plugin entry in `~/.local/share/noctalia/sources/local-plugins/catalog.toml`:
   ```toml
   [[plugin]]
   id = "hamzzaqureshi/quran-verse"
   name = "Quran Verse"
   version = "1.0.0"
   author = "hamzzaqureshi"
   license = "MIT"
   icon = "book"
   description = "Daily Quran verse desktop widget with English Hilali-Khan translation and random verse exploration for Noctalia."
   plugin_api = 24
   tags = ["desktop", "language", "time", "utility"]
   ```

4. Register the source and enable the widget:
   ```bash
   noctalia msg plugins source add local-plugins path ~/.local/share/noctalia/sources/local-plugins
   noctalia msg plugins enable hamzzaqureshi/quran-verse
   ```

5. Position the widget on your desktop:
   ```bash
   noctalia msg desktop-widgets-toggle-edit
   ```

---

## Technical Architecture

The widget runs inside Noctalia's Luau runtime. Network queries execute asynchronously with automatic primary and secondary API failover:

```mermaid
flowchart TD
    A[Widget Initialization] --> B{Cache Exists for Today?}
    B -- Yes --> C[Load verse.json Instant Render]
    B -- No --> D{Offline Cold Start?}
    D -- Yes --> E[Seed DEFAULT_OFFLINE_VERSE 1:1]
    D -- No --> F[Calculate Day Index 1-6236]
    F --> G[Query Quran.com API v4]
    G -- 200 OK --> H[Parse Hilali-Khan Translation]
    G -- Failure / Timeout --> I[Query QuranEnc API Fallback]
    I -- 200 OK --> H
    I -- Failure --> J[Display Cached / Offline Seed]
    H --> K[Write to verse.json]
    K --> L[Render Consolidated UI]
    L --> M[Refill 2-Slot Prefetch Pool]
```

### Directory Structure

```text
noctalia-quran-verse-widget/
├── .gitignore             # Git ignore patterns
├── .luaurc                # Luau type checker configuration
├── LICENSE                # MIT License
├── README.md              # Project documentation
├── assets/
│   ├── desktop.png        # Desktop context preview
│   └── preview.png        # Widget preview screenshot
├── install.sh             # Automated installer
├── main.luau              # Widget UI and lifecycle implementation
├── plugin.toml            # Noctalia plugin manifest
├── tests/
│   └── test_edge_cases.lua # Edge-case unit test suite
├── thumbnail.webp         # Catalog presentation card
└── uninstall.sh           # Clean uninstallation script
```

---

## Verification and Testing

Lint the manifest and check Luau definitions:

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
Test 1: Normal translation
  Pass: In the Name of Allah, the Most Beneficent, the Most Merciful.
Test 2: Surah Al-Mu'minun 23:72 with Arabic calligraphy
  Pass: Length 181 chars
Test 3: Footnotes and tags
  Pass: Some verse texttest.
Test 4: Citation formatting without Surah prefix
  Pass: Surah Sad 38:88
Test 5: Citation formatting with existing Surah prefix
  Pass: Surah Al-Baqarah 2:255
Test 6: Copy formatted output verification
  Pass: Copy formatted output contains Surah name and verse number
All edge case unit tests PASSED
```

---

## Uninstallation

To cleanly remove the widget from Noctalia:

```bash
./uninstall.sh
```

This disables the plugin, removes the files from `~/.local/share/noctalia/sources/local-plugins/quran-verse`, and removes the source registration if no other local plugins remain.

---

## License

This project is licensed under the [MIT License](LICENSE).

Scripture text and translations remain the property of their respective publishers. English translation by Dr. Muhammad Taqi-ud-Din al-Hilali and Dr. Muhammad Muhsin Khan. APIs provided courtesy of [Quran.com](https://quran.com) and [QuranEnc.com](https://quranenc.com).
