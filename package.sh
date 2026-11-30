#!/usr/bin/env bash
# Build the release zip for the other machine (or a GitHub release).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
VERSION="$(tr -d '
' < "$ROOT/VERSION")"
OUT="$ROOT/dist/antlers-rune-plugins-$VERSION.zip"

mkdir -p "$ROOT/dist"
rm -f "$OUT"

cd "$ROOT"
zip -qr "$OUT" plugins README.md LICENSE VERSION CHANGELOG.md install.sh install.ps1

echo "Wrote $OUT"
