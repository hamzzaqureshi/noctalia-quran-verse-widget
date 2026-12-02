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

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
MANIFEST="${SCRIPT_DIR}/plugin.toml"
if [ ! -f "${MANIFEST}" ]; then
    echo -e "${RED}[ERROR] Missing plugin.toml in ${SCRIPT_DIR}.${RESET}" >&2
    exit 1
fi

toml_val() {
    local key="$1"
    awk -v k="$key" '
        /^\[/ { exit }
        $0 ~ "^[[:space:]]*" k "[[:space:]]*=" {
            val = $0
            sub(/^[^=]*=[[:space:]]*/, "", val)
            sub(/[[:space:]]*$/, "", val)
            sub(/^"/, "", val)
            sub(/"$/, "", val)
            print val
            exit
        }
    ' "${MANIFEST}"
}

toml_raw() {
    local key="$1"
    awk -v k="$key" '
        /^\[/ { exit }
        $0 ~ "^[[:space:]]*" k "[[:space:]]*=" {
            val = $0
            sub(/^[^=]*=[[:space:]]*/, "", val)
            sub(/[[:space:]]*$/, "", val)
            print val
            exit
        }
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

if [ -z "${PLUGIN_ID}" ] || [ -z "${PLUGIN_NAME}" ] || [ -z "${PLUGIN_VERSION}" ]; then
    echo -e "${RED}[ERROR] Invalid plugin.toml metadata in ${MANIFEST}.${RESET}" >&2
    exit 1
fi

LOCAL_SOURCE="${HOME}/.local/share/noctalia/sources/local-plugins"
TARGET_DIR="${LOCAL_SOURCE}/${PLUGIN_SLUG}"

REQUIRED_ASSETS=(
    "plugin.toml"
    "main.luau"
    "search_panel.luau"
    "quran_core.luau"
    "lib"
)

RELEASE_ASSETS=(
    "plugin.toml"
    "main.luau"
    "search_panel.luau"
    "quran_core.luau"
    "lib"
    "assets"
    "tests"
    "thumbnail.webp"
    "LICENSE"
    "README.md"
    "install.sh"
    "uninstall.sh"
)

for asset in "${REQUIRED_ASSETS[@]}"; do
    if [ ! -e "${SCRIPT_DIR}/${asset}" ]; then
        echo -e "${RED}[ERROR] Missing required release asset: ${SCRIPT_DIR}/${asset}${RESET}" >&2
        exit 1
    fi
done

# 1. Setup local catalog directory from plugin.toml metadata (preserving other local plugins)
mkdir -p "${LOCAL_SOURCE}"
EXISTING_CATALOG=""
if [ -f "${LOCAL_SOURCE}/catalog.toml" ]; then
    EXISTING_CATALOG="$(awk -v target_id="${PLUGIN_ID}" '
        function flush_block() {
            sub(/\n+$/, "", block)
            if (block != "" && block_id != target_id) {
                if (out != "") out = out "\n\n"
                out = out block
            }
            block = ""; block_id = ""
        }
        /^[[:space:]]*\[\[plugin\]\]/ { flush_block() }
        {
            if (block != "" || $0 ~ /^[[:space:]]*\[\[plugin\]\]/) {
                block = (block == "") ? $0 : (block "\n" $0)
                if ($0 ~ /^[[:space:]]*id[[:space:]]*=/) {
                    idv = $0
                    sub(/^[^=]*=[[:space:]]*"?/, "", idv)
                    sub(/"?[[:space:]]*$/, "", idv)
                    block_id = idv
                }
            }
        }
        END { flush_block(); printf "%s", out }
    ' "${LOCAL_SOURCE}/catalog.toml")"
fi

{
    if [ -n "${EXISTING_CATALOG}" ]; then
        printf "%s\n\n" "${EXISTING_CATALOG}"
    fi
    cat << EOF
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
} > "${LOCAL_SOURCE}/catalog.toml"

# 2. Install release assets into the catalog
TARGET_REAL=""
if [ -d "${TARGET_DIR}" ] && [ ! -L "${TARGET_DIR}" ]; then
    TARGET_REAL="$(cd "${TARGET_DIR}" && pwd -P)"
fi

if [ "${SCRIPT_DIR}" = "${TARGET_REAL}" ]; then
    echo -e "${GREEN}✓${RESET} Repository already installed at: ${CYAN}${TARGET_DIR}${RESET}"
else
    if [ -L "${TARGET_DIR}" ] || { [ -e "${TARGET_DIR}" ] && [ ! -d "${TARGET_DIR}" ]; }; then
        rm -rf "${TARGET_DIR}"
        mkdir -p "${TARGET_DIR}"
    elif [ -d "${TARGET_DIR}" ] && [ -e "${TARGET_DIR}/.git" ]; then
        echo -e "${CYAN}•${RESET} Preserving existing git repository in ${CYAN}${TARGET_DIR}/.git${RESET}"
    elif [ -d "${TARGET_DIR}" ]; then
        rm -rf "${TARGET_DIR}"
        mkdir -p "${TARGET_DIR}"
    else
        mkdir -p "${TARGET_DIR}"
    fi

    for asset in "${RELEASE_ASSETS[@]}"; do
        src="${SCRIPT_DIR}/${asset}"
        dest="${TARGET_DIR}/${asset}"
        rm -rf "${dest}"
        if [ -e "${src}" ]; then
            cp -a "${src}" "${dest}"
        fi
    done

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
