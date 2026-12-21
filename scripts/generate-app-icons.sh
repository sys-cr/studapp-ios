#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Bodo Steffen
# Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
# Render the SVG sources under docs/icons/app-icon/ into the 1024×1024 PNGs
# of the AppIcon asset catalog. The SVG is the source of truth.
#
# Prerequisite: librsvg (rsvg-convert). Install: `brew install librsvg`.

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SRC_DIR="$REPO_ROOT/docs/icons/app-icon"
OUT_DIR="$REPO_ROOT/App/Assets.xcassets/AppIcon.appiconset"

if ! command -v rsvg-convert >/dev/null 2>&1; then
  echo "rsvg-convert not found. Install with: brew install librsvg" >&2
  exit 1
fi

# Background color per variant. Apple rejects 1024×1024 marketing icons
# that contain an alpha channel (App Store validation code 90717). Light
# and Dark are rendered onto an opaque brand background; Tinted stays
# transparent – iOS 18+ overlays the system tint color and needs the
# alpha to pass through.
declare -a BACKGROUNDS=(
    "Light:#5D3DC0"
    "Dark:#7D5EE8"
    "Tinted:transparent"
)

for entry in "${BACKGROUNDS[@]}"; do
  variant="${entry%%:*}"
  background="${entry#*:}"
  src="$SRC_DIR/AppIcon-$variant.svg"
  out="$OUT_DIR/AppIcon-$variant.png"
  if [[ ! -f "$src" ]]; then
    echo "Source missing: $src" >&2
    exit 1
  fi
  if [[ "$background" == "transparent" ]]; then
    rsvg-convert -w 1024 -h 1024 "$src" -o "$out"
  else
    rsvg-convert -w 1024 -h 1024 -b "$background" "$src" -o "$out"
  fi
  echo "Wrote: $out (bg: $background)"
done

# AppLogo.imageset (inline brand logo in the overview top bar) uses the
# same centered Light variant as the Springboard AppIcon. Mirror it
# explicitly here, otherwise the inline asset can drift behind an older
# generator run – the top bar would then show the old (off-center) "S"
# while the Springboard icon is already correctly centered.
APP_LOGO_OUT="$REPO_ROOT/App/Assets.xcassets/AppLogo.imageset/AppLogo.png"
if [[ -d "$(dirname "$APP_LOGO_OUT")" ]]; then
  cp "$OUT_DIR/AppIcon-Light.png" "$APP_LOGO_OUT"
  echo "Wrote: $APP_LOGO_OUT (mirror of AppIcon-Light)"
else
  echo "  ! AppLogo.imageset not found – skipping sync." >&2
fi
