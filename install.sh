#!/usr/bin/env bash
# Noctalia Quran Verse Widget Installer
# Author: Hamza Qureshi (hamzzaqureshi)
set -euo pipefail

BOLD="\033[1m"; GREEN="\033[32m"; BLUE="\033[34m"; CYAN="\033[36m"; RED="\033[31m"; RESET="\033[0m"

AUTO_YES=false
[[ "${1:-}" =~ ^(-y|--yes)$ ]] && AUTO_YES=true

echo -e "${BOLD}${BLUE}==> Installing Noctalia Quran Verse Desktop Widget...${RESET}"

if ! command -v noctalia &>/dev/null; then
    echo -e "${RED}[ERROR] 'noctalia' command not found in PATH.${RESET}" >&2
    exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MANIFEST="${SCRIPT_DIR}/plugin.toml"
if [ ! -f "${MANIFEST}" ]; then
    echo -e "${RED}[ERROR] Missing plugin.toml in ${SCRIPT_DIR}.${RESET}" >&2
    exit 1
fi

toml_val() {
    local key="$1"
    awk -F' *= *' -v k="$key" '
        /^\[/ { exit }
        $1 == k {
            val = $2
            sub(/^"/, "", val); sub(/"$/, "", val)
            print val
            exit
        }
    ' "${MANIFEST}"
}

toml_raw() {
    local key="$1"
    awk -F' *= *' -v k="$key" '
        /^\[/ { exit }
        $1 == k { print $2; exit }
    ' "${MANIFEST}"
}

PLUGIN_SLUG="quran-verse"
PLUGIN_ID="$(toml_val id)"
PLUGIN_NAME="$(toml_val name)"
PLUGIN_VERSION="$(toml_val version)"
PLUGIN_AUTHOR="${PLUGIN_ID%%/*}"
PLUGIN_LICENSE="$(toml_val license)"
PLUGIN_ICON="$(toml_val icon)"
PLUGIN_DESC="$(toml_val description)"
PLUGIN_API="$(toml_raw plugin_api)"
PLUGIN_TAGS="$(toml_raw tags)"

LOCAL_SOURCE="${HOME}/.local/share/noctalia/sources/local-plugins"
TARGET_DIR="${LOCAL_SOURCE}/${PLUGIN_SLUG}"

# 1. Setup local catalog directory from plugin.toml metadata
mkdir -p "${LOCAL_SOURCE}"
cat << EOF > "${LOCAL_SOURCE}/catalog.toml"
[[plugin]]
id = "${PLUGIN_ID}"
name = "${PLUGIN_NAME}"
version = "${PLUGIN_VERSION}"
author = "${PLUGIN_AUTHOR}"
license = "${PLUGIN_LICENSE}"
icon = "${PLUGIN_ICON}"
description = "${PLUGIN_DESC}"
plugin_api = ${PLUGIN_API}
tags = ${PLUGIN_TAGS}
EOF

# 2. Install plugin files into the catalog
if [ "${SCRIPT_DIR}" = "${TARGET_DIR}" ]; then
    echo -e "${GREEN}✓${RESET} Repository already installed at: ${CYAN}${TARGET_DIR}${RESET}"
else
    if [ -L "${TARGET_DIR}" ] || [ -d "${TARGET_DIR}" ]; then
        rm -rf "${TARGET_DIR}"
    fi

    mkdir -p "${TARGET_DIR}"
    cp -r "${SCRIPT_DIR}"/. "${TARGET_DIR}/"
    echo -e "${GREEN}✓${RESET} Installed plugin into catalog: ${CYAN}${TARGET_DIR}${RESET}"
fi

# 3. Register source in Noctalia if missing
if ! noctalia msg plugins source list 2>/dev/null | grep -q "local-plugins"; then
    noctalia msg plugins source add local-plugins path "${LOCAL_SOURCE}" >/dev/null 2>&1 || true
    echo -e "${GREEN}✓${RESET} Registered 'local-plugins' source."
fi

# 4. Enable plugin
STATUS="$(noctalia msg plugins enable "${PLUGIN_ID}" 2>&1 || true)"
echo -e "${GREEN}✓${RESET} Plugin enabled: ${CYAN}${STATUS}${RESET}"

echo -e "\n${BOLD}${GREEN}Installation Complete!${RESET}"
echo -e "Open the widget layout editor anytime to place or reposition it:"
echo -e "  ${CYAN}noctalia msg desktop-widgets-toggle-edit${RESET}\n"

if [ "${AUTO_YES}" = true ]; then
    noctalia msg desktop-widgets-toggle-edit || true
elif [ -t 0 ]; then
    read -p "Open widget layout editor now? [y/N] " -n 1 -r
    echo ""
    [[ $REPLY =~ ^[Yy]$ ]] && noctalia msg desktop-widgets-toggle-edit || true
fi
