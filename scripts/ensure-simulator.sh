#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Bodo Steffen
# Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
#
# Makes sure a simulator of the given name exists. A runner image may ship
# only newer models; the device type is still part of Xcode, so a missing one
# is created. With --boot every running simulator is shut down and this one is
# started; the script returns once it has finished starting.
#
# Usage: scripts/ensure-simulator.sh [--boot] "iPhone 16 Pro" iPhone-16-Pro

set -euo pipefail

boot=false
if [ "${1:-}" = "--boot" ]; then
    boot=true
    shift
fi
if [ $# -ne 2 ]; then
    echo "Usage: $0 [--boot] <name> <device type>" >&2
    exit 2
fi
name="$1"
type="com.apple.CoreSimulator.SimDeviceType.$2"

if ! xcrun simctl list devices available | grep -qF "$name ("; then
    # Newest runtime that supports the model; an image may also carry
    # device-specific runtimes that refuse it.
    runtime="$(xcrun simctl list runtimes -j | jq -r --arg type "$type" '
        [.runtimes[] | select(.isAvailable and any(.supportedDeviceTypes[]?;
            .identifier == $type))]
        | sort_by(.version | split(".") | map(tonumber)) | last | .identifier')"
    xcrun simctl create "$name" "$type" "$runtime"
fi
xcrun simctl list devices available | grep -F "$name ("

if $boot; then
    # The newest system version, which is what OS=latest picks for the tests.
    device="$(xcrun simctl list devices available -j | jq -r --arg name "$name" '
        [.devices | to_entries[]
            | (.key | capture("iOS-(?<v>[0-9-]+)$").v | split("-") | map(tonumber)) as $version
            | .value[] | select(.name == $name) | {version: $version, udid}]
        | sort_by(.version) | last | .udid')"
    xcrun simctl shutdown all
    xcrun simctl bootstatus "$device" -b
fi
