#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Bodo Steffen
# Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
#
# Selects the newest stable Xcode installed on the runner. CI and release
# always build with the current toolchain instead of a pin that silently
# ages; betas and release candidates are skipped.

set -euo pipefail

latest="$(ls -d /Applications/Xcode_*.app 2>/dev/null |
    grep -viE 'beta|rc|release_candidate' |
    sed -E 's|.*/Xcode_([0-9.]+)\.app$|\1 &|' |
    sort -t. -k1,1n -k2,2n -k3,3n |
    tail -1 | cut -d' ' -f2)"

if [ -z "$latest" ]; then
    echo "No stable Xcode found under /Applications" >&2
    exit 1
fi

sudo xcode-select -s "$latest/Contents/Developer"
xcodebuild -version
