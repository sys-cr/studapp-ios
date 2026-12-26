#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Bodo Steffen
# Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
#
# Line coverage per package, and a ratchet against the last measured
# numbers. Two sources, because they measure different things:
#   spm.<Package>     `swift test --enable-code-coverage` on macOS – fast, but
#                     every `#if os(iOS)` path (persistence, UI) compiles away.
#   xcode.<Target>    the UnitAndSnapshot test plan on a simulator – the real
#                     iOS build of StudIpCore, StudIpPlatform, StudIpUI and
#                     the app (StudApp).
#
#   scripts/coverage.sh spm [Package…]        run swift test with coverage, print
#   scripts/coverage.sh spm-extract Package   print from the last coverage run
#   scripts/coverage.sh xcresult Bundle.xcresult
#   scripts/coverage.sh check results.txt     compare with scripts/coverage-minimum.txt
#
# Output lines are "<key> <percent>", e.g. "spm.StudIpCore 71.43". `check`
# fails when a key drops more than COVERAGE_TOLERANCE (default 0.3)
# percentage points below its minimum – a little slack for code paths that
# depend on timing – or when a key with a minimum was not measured at all.
# Portable bash 3.2; JSON is read with plutil, no python or jq needed.

set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

MINIMUM_FILE="scripts/coverage-minimum.txt"
TOLERANCE="${COVERAGE_TOLERANCE:-0.3}"

# Line coverage of the package's own Sources/ from the profile of the last
# `swift test --enable-code-coverage`; tests and dependencies are excluded.
spm_extract() {
    local pkg="$1" bin profdata binary report
    bin="$(cd "Packages/$pkg" && swift build --show-bin-path 2>/dev/null)" || return 1
    profdata="$bin/codecov/default.profdata"
    # The test bundle is `<Pkg>Tests.xctest` with the swiftbuild backend
    # (Swift 6.2+) and `<Pkg>PackageTests.xctest` with the native one.
    local name
    for name in "${pkg}Tests" "${pkg}PackageTests"; do
        binary="$bin/$name.xctest/Contents/MacOS/$name"
        [ -f "$binary" ] && break
    done
    if [ ! -f "$profdata" ] || [ ! -e "$binary" ]; then
        echo "no coverage data for $pkg – run swift test --enable-code-coverage first" >&2
        return 1
    fi
    report="$(xcrun llvm-cov report "$binary" -instr-profile "$profdata" \
        -ignore-filename-regex '(/Tests/|/\.build/|/checkouts/)' 2>/dev/null)" || return 1
    # TOTAL columns: regions, missed, cover, functions, missed, executed,
    # lines, missed lines, cover, …
    printf '%s\n' "$report" | awk -v key="spm.$pkg" '
        $1 == "TOTAL" { if ($8 > 0) printf "%s %.2f\n", key, 100 * ($8 - $9) / $8; found = 1 }
        END { if (!found) exit 1 }'
}

spm_run() {
    local pkg status=0
    for pkg in "$@"; do
        if ! (cd "Packages/$pkg" && swift test --enable-code-coverage >/dev/null 2>&1); then
            echo "swift test failed for $pkg" >&2
            status=1
            continue
        fi
        spm_extract "$pkg" || status=1
    done
    return $status
}

# Per-target line coverage from an xcresult bundle; only the four product
# targets, never the test bundles.
xcresult_extract() {
    local bundle="$1" json i name covered executable
    json="$(mktemp)"
    xcrun xccov view --report --only-targets --json "$bundle" >"$json" 2>/dev/null || {
        rm -f "$json"
        echo "cannot read coverage from $bundle" >&2
        return 1
    }
    i=0
    while name="$(plutil -extract "$i.name" raw -o - "$json" 2>/dev/null)"; do
        covered="$(plutil -extract "$i.coveredLines" raw -o - "$json")"
        executable="$(plutil -extract "$i.executableLines" raw -o - "$json")"
        name="${name%.app}"
        name="${name%.framework}"
        name="${name%.o}"
        case "$name" in
            StudIpCore | StudIpPlatform | StudIpUI | StudApp)
                awk -v key="xcode.$name" -v c="$covered" -v e="$executable" \
                    'BEGIN { if (e > 0) printf "%s %.2f\n", key, 100 * c / e }'
                ;;
        esac
        i=$((i + 1))
    done
    rm -f "$json"
}

check() {
    local results="$1" status=0 key minimum current
    while read -r key minimum; do
        case "$key" in '' | '#'*) continue ;; esac
        current="$(awk -v k="$key" '$1 == k { print $2 }' "$results" | tail -1)"
        if [ -z "$current" ]; then
            echo "✗ $key: not measured (minimum $minimum %)"
            status=1
        elif awk -v c="$current" -v m="$minimum" -v t="$TOLERANCE" 'BEGIN { exit !(c + t < m) }'; then
            echo "✗ $key: $current % < minimum $minimum %"
            status=1
        elif awk -v c="$current" -v m="$minimum" 'BEGIN { exit !(c >= m + 1) }'; then
            echo "✓ $key: $current % (minimum $minimum % – raise it in $MINIMUM_FILE)"
        else
            echo "✓ $key: $current % (minimum $minimum %)"
        fi
    done <"$MINIMUM_FILE"
    return $status
}

case "${1:-}" in
    spm)
        shift
        [ $# -eq 0 ] && set -- StudIpCore StudIpPlatform StudIpUI
        spm_run "$@"
        ;;
    spm-extract) spm_extract "$2" ;;
    xcresult) xcresult_extract "$2" ;;
    check) check "$2" ;;
    *)
        sed -n '4,22p' "$0"
        exit 2
        ;;
esac
