#!/usr/bin/env bash
# Install the Antlers Labs Rune plugins into OpenCode Rune's user plugins folder.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PLUGINS=(git secrets duck)
CHANNEL="${RUNE_CHANNEL:-auto}"
DEST=""
DRY_RUN=0

usage() {
    cat <<'EOF'
Install the Antlers Labs Rune plugins.

Usage:
  ./install.sh [--channel dev|stable|beta|debug|auto] [--dest DIR] [--dry-run]

Options:
  --channel  Which OpenCode Rune profile to install into. Default: auto, which
             uses the only existing profile, or dev when none exists.
  --dest     Install into DIR directly (the profile folder that holds plugins/).
  --dry-run  Print what would be installed without copying.
  -h, --help Show this help.

After installing, restart OpenCode Rune. It asks once per plugin to enable it.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --channel)
            [[ $# -ge 2 ]] || { echo "error: --channel needs a value" >&2; exit 1; }
            CHANNEL="$2"
            shift 2
            ;;
        --channel=*)
            CHANNEL="${1#*=}"
            shift
            ;;
        --dest)
            [[ $# -ge 2 ]] || { echo "error: --dest needs a value" >&2; exit 1; }
            DEST="$2"
            shift 2
            ;;
        --dest=*)
            DEST="${1#*=}"
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "error: unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

case "$CHANNEL" in
    auto|dev|stable|beta|debug) ;;
    *)
        echo "error: --channel must be dev, stable, beta, debug or auto" >&2
        exit 1
        ;;
esac

case "$(uname -s)" in
    Linux*) base="${XDG_DATA_HOME:-$HOME/.local/share}" ;;
    Darwin) base="$HOME/Library/Application Support" ;;
    MINGW*|MSYS*|CYGWIN*) base="${APPDATA:-$HOME/AppData/Roaming}" ;;
    *)
        echo "error: unsupported OS: $(uname -s). Use install.ps1 on Windows." >&2
        exit 1
        ;;
esac

suffix() {
    case "$1" in
        dev) printf '' ;;
        stable) printf '.stable' ;;
        beta) printf '.beta' ;;
        debug) printf '.debug' ;;
    esac
}

if [[ -n "$DEST" ]]; then
    target="$DEST"
elif [[ "$CHANNEL" == "auto" ]]; then
    found=()
    for c in dev stable beta debug; do
        [[ -d "$base/rune-opencode$(suffix "$c")" ]] && found+=("$c")
    done
    if [[ ${#found[@]} -eq 0 ]]; then
        CHANNEL=dev
        target="$base/rune-opencode"
        echo "No Rune profile found under $base; using the dev profile."
    elif [[ ${#found[@]} -eq 1 ]]; then
        CHANNEL="${found[0]}"
        target="$base/rune-opencode$(suffix "$CHANNEL")"
    else
        echo "Multiple Rune profiles found under $base:" >&2
        for c in "${found[@]}"; do
            echo "  $c: $base/rune-opencode$(suffix "$c")" >&2
        done
        echo "Choose one with --channel dev|stable|beta|debug." >&2
        exit 1
    fi
else
    target="$base/rune-opencode$(suffix "$CHANNEL")"
fi

plugins="$target/plugins"
echo "Installing Antlers Labs Rune plugins"
echo "  from:    $ROOT/plugins"
echo "  into:    $plugins"
echo "  profile: $CHANNEL"

if [[ $DRY_RUN -eq 1 ]]; then
    for p in "${PLUGINS[@]}"; do
        [[ -f "$ROOT/plugins/$p/plugin.toml" ]] || { echo "error: missing $ROOT/plugins/$p/plugin.toml" >&2; exit 1; }
        echo "  would install $p"
    done
    exit 0
fi

mkdir -p "$plugins"
for p in "${PLUGINS[@]}"; do
    src="$ROOT/plugins/$p"
    [[ -f "$src/plugin.toml" ]] || { echo "error: $src/plugin.toml not found" >&2; exit 1; }
    rm -rf "$plugins/$p"
    cp -R "$src" "$plugins/$p"
    echo "  installed $p"
done

cat <<'EOF'

Done. Restart OpenCode Rune.
On the next launch it asks to enable each plugin once; click Enable.
Updates change the plugin's files, so Rune asks again after an update.
EOF
