#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Bodo Steffen
# Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
#
# The one command a change has to pass before it counts as done. Runs
# lint, the package tests and the simulator test plan (CI adds the Release
# build, the DocC build and the accessibility audit),
# because `swift test` on macOS skips every `#if os(iOS)` test (the whole
# persistence layer) – plus structural guards, and fails loudly: a step that
# cannot run, a skipped test or a run of zero tests is a failure, never a
# silent "OK".
#
#   ./scripts/check.sh            full run
#   ./scripts/check.sh --guards   structural guards only (seconds)
#   ./scripts/check.sh --tests    tests only (CI lints in a job of its own)
#
#   DESTINATION='platform=iOS Simulator,id=<udid>' to pick a simulator. It has to
#   run an iOS version the snapshot references fit (SnapshotMatrix.swift).
#
# Portable on purpose (bash 3.2 on macOS): no `xargs -d`, no `grep -P`.

set -uo pipefail
cd "$(dirname "$0")/.."

failed=()
fail() { failed+=("$1"); printf '\n✗ %s\n' "$1"; }
ok() { printf '✓ %s\n' "$1"; }
LOG_DIR="${CHECK_LOG_DIR:-$(mktemp -d)}"
mkdir -p "$LOG_DIR"

# ── Guard 1: toolchain drift ─────────────────────────────────────────────────
# CI always builds with the newest stable Xcode on the runner
# (scripts/select-latest-xcode.sh) and the current Swift on Linux. A fixed pin
# ages silently until the code uses a language feature the pinned compiler
# does not know – then every CI build breaks.
guard_toolchain() {
    local status=0 pins
    pins="$(grep -n 'Xcode_[0-9]' .github/workflows/*.yml || true)"
    if [ -n "$pins" ]; then
        printf 'workflows pin a fixed Xcode – use scripts/select-latest-xcode.sh:\n%s\n' "$pins"
        status=1
    fi
    pins="$(grep -nE 'swift-version:|image: swift:[0-9]|swift:[0-9][0-9.]* ' .github/workflows/*.yml || true)"
    if [ -n "$pins" ]; then
        printf 'workflows pin a fixed Swift version – use swift:latest:\n%s\n' "$pins"
        status=1
    fi
    if ! grep -q 'select-latest-xcode.sh' .github/workflows/ci.yml; then
        echo "ci.yml must select Xcode via scripts/select-latest-xcode.sh"
        status=1
    fi
    return $status
}

# Tests of StudIpCore inherit StudIpTestCase: a plain XCTestCase can hang on Linux.
guard_core_test_base() {
    ! grep -rnE 'class [A-Za-z0-9_]+:[[:space:]]*XCTestCase' Packages/StudIpCore/Tests --exclude=StudIpTestCase.swift
}

# ── Guard: signing team ──────────────────────────────────────────────────────
# Choosing a team in Xcode writes its ID into the project file. The team
# belongs into Config/Signing.local.xcconfig, which Git ignores.
guard_signing_team() {
    local hits
    hits="$(git grep -nE '(DEVELOPMENT_TEAM|DevelopmentTeam)[^=]*= *"?[A-Z0-9]{10}' \
        -- '*.pbxproj' '*.xcconfig' '*.xcscheme' | grep -v ABCDE12345 || true)"
    if [ -n "$hits" ]; then
        printf 'signing team in a tracked file – use Config/Signing.local.xcconfig:\n%s\n' "$(printf '%s' "$hits" | cut -d: -f1,2)"
        return 1
    fi
}

# ── Guard 2: web view navigation ─────────────────────────────────────────────
# A `.other` navigation that is allowed unconditionally lets a
# `<meta http-equiv="refresh">` that slipped through the sanitizer load a
# foreign page inside the app.
guard_webview_navigation() {
    local hits
    hits="$(grep -rn -A3 'case \.other' Packages App --include='*.swift' | grep 'decisionHandler(\.allow)' || true)"
    if [ -n "$hits" ]; then
        printf 'unconditional .allow for .other navigation:\n%s\n' "$hits"
        return 1
    fi
}

# ── Guard 3: personal data in the unified log ────────────────────────────────
# `privacy: .public` puts a value into every sysdiagnose in clear text. User
# and course IDs, JSON:API paths (they carry user, course and message IDs) and
# `String(describing: error)` (it can carry server `detail` text) must be
# logged `.private(mask: .hash)`: still correlatable, never readable. So must
# the organization id, which is the address of the person's university.
LOG_PRIVACY_PATTERN='\\\((String\(describing: *err[A-Za-z]*\)|[A-Za-z_.]*([Uu]ser_?[Ii][Dd]|[Oo]rg(anization)?Id|[Pp]ath|[Dd]etail|messageId|msg\.id|message\.id)[A-Za-z_.]*|[A-Za-z_.]*([Cc]ourse\.id|([Cc]ourse|[Ff]older|[Tt]hread|[Nn]ode)Id)), *privacy: *\.public *\)'
# `BootTimeline` writes its `info` in clear text.
TIMELINE_INFO_PATTERN='info: ".*\\\([^)]*(Id|\.id|[Pp]ath)[ )]'

guard_log_privacy() {
    local hits
    hits="$(grep -rnE --include='*.swift' --exclude-dir=.build -e "$LOG_PRIVACY_PATTERN" -e "$TIMELINE_INFO_PATTERN" Packages App Extensions 2>/dev/null || true)"
    if [ -n "$hits" ]; then
        printf 'personal data logged with privacy: .public – use .private(mask: .hash):\n%s\n' "$hits"
        return 1
    fi
}

# ── Guard 4: license headers ─────────────────────────────────────────────────
# Every Swift source declares GPL-3.0-or-later, and every file that carries the
# SPDX identifier points to the section-7 additional terms on the line right
# after its copyright line (SUPPLEMENTAL-TERMS.txt). CI checks the same.
LICENSE_POINTER='Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt'
LICENSE_HEADER_PATHS='App Packages Extensions StudAppTests StudAppUITests scripts'

# The files a commit would publish: tracked plus untracked-but-not-ignored.
license_header_files() {
    # shellcheck disable=SC2086 # the path list is split on purpose
    git ls-files -co --exclude-standard -- $LICENSE_HEADER_PATHS | while read -r f; do
        [ "${f%.md}" = "$f" ] && [ -f "$f" ] && echo "$f"
    done
}

guard_license_headers() {
    local status=0 missing f
    missing="$(license_header_files | while read -r f; do
        [ "${f%.swift}" != "$f" ] || continue
        grep -q 'SPDX-License-Identifier: GPL-3.0-or-later' "$f" || echo "$f"
    done)"
    if [ -n "$missing" ]; then
        printf 'Swift files without SPDX-License-Identifier: GPL-3.0-or-later:\n%s\n' "$missing"
        status=1
    fi
    missing="$(license_header_files | while read -r f; do
        grep -q 'SPDX-License-Identifier: GPL-3.0-or-later' "$f" || continue
        awk -v p="$LICENSE_POINTER" 'prev ~ /SPDX-FileCopyrightText: / && index($0, p) { found = 1 } { prev = $0 } END { exit !found }' "$f" ||
            echo "$f"
    done)"
    if [ -n "$missing" ]; then
        printf 'no "%s" line right after the copyright line:\n%s\n' "$LICENSE_POINTER" "$missing"
        status=1
    fi
    return $status
}

# Every guard must catch a known-bad sample, and the log guard must let a
# harmless one through – a guard that never fires, or always fires, is noise.
self_test_guards() {
    local tmp status=0
    tmp="$(mktemp -d)"
    mkdir -p "$tmp/Packages" "$tmp/App"
    printf 'switch t {\ncase .other:\n    decisionHandler(.allow)\n}\n' >"$tmp/Packages/Bad.swift"
    if (cd "$tmp" && guard_webview_navigation >/dev/null); then
        echo "navigation guard misses a known-bad sample"
        status=1
    fi
    printf '%s\n' 'logger.info("n=\(count, privacy: .public) \(userId, privacy: .private(mask: .hash))")' >"$tmp/App/Good.swift"
    if ! (cd "$tmp" && guard_log_privacy >/dev/null); then
        echo "log privacy guard flags a harmless sample"
        status=1
    fi
    local bad
    for bad in 'userId=\(userId, privacy: .public)' 'path=\(url.path, privacy: .public)' \
        'error=\(String(describing: error), privacy: .public)' 'id=\(self.currentUserId, privacy: .public)' \
        'course=\(course.id, privacy: .public)' 'courseId=\(self.courseId, privacy: .public)' \
        'orgId=\(session.orgId, privacy: .public)' '", info: "orgId=\(orgId) skip'; do
        printf 'logger.error("%s")\n' "$bad" >"$tmp/App/Bad.swift"
        if (cd "$tmp" && guard_log_privacy >/dev/null); then
            echo "log privacy guard misses: $bad"
            status=1
        fi
    done
    # Header samples in a git work tree of their own: the guard lists files via git.
    local htmp="$tmp/headers"
    mkdir -p "$htmp/App" && git -C "$htmp" init -q
    printf '// SPDX-License-Identifier: GPL-3.0-or-later\n// SPDX-FileCopyrightText: 2026 Bodo Steffen\n// %s\n' "$LICENSE_POINTER" >"$htmp/App/Header.swift"
    if ! (cd "$htmp" && guard_license_headers >/dev/null); then
        echo "license header guard flags a complete header"
        status=1
    fi
    printf '// SPDX-License-Identifier: GPL-3.0-or-later\n// SPDX-FileCopyrightText: 2026 Bodo Steffen\n//\n' >"$htmp/App/Header.swift"
    if (cd "$htmp" && guard_license_headers >/dev/null); then
        echo "license header guard misses a header without the section-7 pointer"
        status=1
    fi
    printf '// %s\n' "$LICENSE_POINTER" >"$htmp/App/Header.swift"
    if (cd "$htmp" && guard_license_headers >/dev/null); then
        echo "license header guard misses a Swift file without SPDX identifier"
        status=1
    fi
    # Five control structures inside each other are one too many, four are not.
    local nested="$tmp/nesting"
    mkdir -p "$nested"
    printf 'func f() { if a { if b { if c { if d { if e { } } } } } }\n' >"$nested/Deep.swift"
    if ./scripts/check-nesting.py "$nested" >/dev/null; then
        echo "nesting guard misses a function that nests too deep"
        status=1
    fi
    printf 'func f() { if a { if b { if c { if d { } } } } }\n' >"$nested/Deep.swift"
    if ! ./scripts/check-nesting.py "$nested" >/dev/null; then
        echo "nesting guard flags a function within the limits"
        status=1
    fi
    # A key without a text, a text without English and a dash between words.
    local texts="$tmp/texts" catalogue='{"strings":{"feat.a.b":{"localizations":{"de":{"stringUnit":{"value":"A – B"}}}}}}'
    mkdir -p "$texts/App" "$texts/Extensions/Widgets"
    printf '%s' "$catalogue" >"$texts/App/Localizable.xcstrings"
    printf '{"strings":{}}' >"$texts/Extensions/Widgets/Localizable.xcstrings"
    printf 'Text("feat.a.missing")\n' >"$texts/App/View.swift"
    if [ "$(./scripts/check-texts.py "$texts" | wc -l | tr -d ' ')" != 3 ]; then
        echo "text guard misses a key, a language or a dash"
        status=1
    fi
    rm -rf "$tmp"
    return $status
}

run_guards() {
    if self_test_guards; then ok "guard self-test"; else fail "guard self-test: a guard does not react to its known samples"; fi
    if guard_toolchain; then ok "toolchain: CI uses the newest stable Xcode"; else fail "toolchain drift"; fi
    if guard_webview_navigation; then ok "web view navigation guard"; else fail "web view navigation guard"; fi
    if guard_signing_team; then ok "signing team guard"; else fail "signing team guard"; fi
    if guard_core_test_base; then ok "StudIpCore test base class"; else fail "StudIpCore tests must inherit StudIpTestCase"; fi
    if ./scripts/check-nesting.py; then ok "nesting and reading effort per function"; else fail "nesting and reading effort per function"; fi
    if ./scripts/check-texts.py; then ok "string catalogues"; else fail "string catalogues (missing key, missing language or dash)"; fi
    if guard_log_privacy; then ok "log privacy guard"; else fail "log privacy guard (personal data .public in the unified log)"; fi
    if guard_license_headers; then ok "license headers (SPDX + section-7 pointer)"; else fail "license headers (SPDX + SUPPLEMENTAL-TERMS.txt pointer)"; fi
}

# ── Test output checks ───────────────────────────────────────────────────────
# Skips are only accepted when a caller names them in $3 (an ERE over the test
# case line).
check_log() {
    local name="$1" log="$2" allowed="${3:-}" skips
    if grep -q 'Executed 0 tests' "$log"; then
        fail "$name: ran zero tests"
    fi
    skips="$(grep -E "Test Case .* skipped" "$log" || true)"
    if [ -n "$allowed" ] && [ -n "$skips" ]; then
        skips="$(printf '%s\n' "$skips" | grep -vE "$allowed" || true)"
    fi
    if [ -n "$skips" ]; then
        printf '%s\n' "$skips"
        fail "$name: skipped tests"
    fi
}

run_lint() {
    # Same bar as CI: errors fail, warnings are reported. As a gate,
    # --strict would stay red for reasons unrelated to the change and teach
    # everyone to ignore it.
    if swiftlint --quiet && swiftformat --lint . >/dev/null 2>&1; then
        ok "lint"
    else
        fail "lint (swiftlint / swiftformat --lint)"
    fi
}

run_tests() {
    local pkg log coverage="$LOG_DIR/coverage.txt"
    : >"$coverage"
    for pkg in StudIpCore StudIpPlatform StudIpUI; do
        log="$LOG_DIR/$pkg.log"
        if (cd "Packages/$pkg" && swift test --enable-code-coverage >"$log" 2>&1); then
            ok "swift test $pkg"
            bash scripts/coverage.sh spm-extract "$pkg" >>"$coverage" || fail "coverage $pkg: no report"
        else
            grep -E 'error:' "$log" | head -20
            fail "swift test $pkg"
        fi
        check_log "swift test $pkg" "$log"
    done

    # The same simulator as CI: the snapshot references fit
    # only some iOS versions, so neither a booted simulator nor the first one
    # in the list will do.
    local destination="${DESTINATION:-platform=iOS Simulator,name=iPhone 16 Pro,OS=latest}"

    # The package tests again, on the simulator: `swift test` above builds for
    # macOS, where every `#if os(iOS)` test – the Core Data repositories, the
    # background sync, the rendered components – compiles away, and the app
    # test plan does not include the package test targets.
    # Known skips: the keychain tests need an entitlement an unhosted package
    # test bundle cannot have. `KeychainInstallResetTests` covers the first
    # launch on the same keychain items and skips for the same reason, as
    # does the keychain test of `DeviceIdStoreTests`, which runs on macOS.
    local counts
    for pkg in StudIpPlatform StudIpUI; do
        log="$LOG_DIR/$pkg-simulator.log"
        if (cd "Packages/$pkg" && xcodebuild test -scheme "$pkg" -destination "$destination" \
            -resultBundlePath "$LOG_DIR/$pkg.xcresult" >"$log" 2>&1); then
            ok "xcodebuild test $pkg (simulator)"
        else
            grep -E 'error:|\*\* TEST' "$log" | head -30
            fail "xcodebuild test $pkg (simulator)"
        fi
        counts="$(grep -E 'Executed [0-9]+ tests?' "$log" | tail -1 | sed -E 's/^[[:space:]]*//')"
        printf '    %s: %s\n' "$pkg" "${counts:-no test summary}"
        [ -n "$counts" ] || fail "xcodebuild test $pkg: no test summary (did the tests run?)"
        check_log "xcodebuild $pkg" "$log" 'KeychainTokenStorageTests|KeychainInstallResetTests|DeviceIdStoreTests test_keychain'
    done

    log="$LOG_DIR/xcode.log"
    local bundle="$LOG_DIR/UnitAndSnapshot.xcresult"
    if xcodebuild test -project Stud.App.xcodeproj -scheme StudApp-Dev -testPlan UnitAndSnapshot \
        -destination "$destination" -resultBundlePath "$bundle" >"$log" 2>&1; then
        ok "xcodebuild test UnitAndSnapshot (simulator)"
    else
        grep -E 'error:|\*\* TEST' "$log" | head -30
        fail "xcodebuild test UnitAndSnapshot (simulator)"
    fi
    check_log "xcodebuild UnitAndSnapshot" "$log"
    [ -d "$bundle" ] && bash scripts/coverage.sh xcresult "$bundle" >>"$coverage"

    # Ratchet: line coverage may not fall below the last measured numbers.
    if bash scripts/coverage.sh check "$coverage"; then
        ok "coverage ratchet"
    else
        fail "coverage ratchet (scripts/coverage-minimum.txt)"
    fi
}

case "${1:-}" in
    --guards) run_guards ;;
    --tests) run_tests ;;
    '') run_guards; run_lint; run_tests ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
esac

echo
echo "Logs: $LOG_DIR"
if [ ${#failed[@]} -gt 0 ]; then
    printf 'Check RED – %d gate(s) failed:\n' "${#failed[@]}"
    printf '  - %s\n' "${failed[@]}"
    exit 1
fi
echo "Check GREEN"
