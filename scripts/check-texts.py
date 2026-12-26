#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Bodo Steffen
# Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
"""Checks the string catalogues.

Every text key named in the Swift code exists (a missing one shows its raw
name on screen), every text has German and English, and no text uses an en or
em dash between words.

    scripts/check-texts.py [ROOT]
"""

import json
import pathlib
import re
import sys

CATALOGUES = {
    "App": ["App/Localizable.xcstrings"],
    "Extensions/Widgets": ["Extensions/Widgets/Localizable.xcstrings"],
}
KEY = re.compile(r'"((?:feat|help|widget|connect|tab)\.[a-z0-9_]+(?:\.[a-z0-9_]+)+)(?: [^"]*)?"')
DASH = re.compile(r"—|\s–\s|\s–$")
# Accessibility identifiers and log categories share the spelling of the keys.
NO_TEXT = re.compile(r"[iI]dentifier|\bid: |category: ")


def values(node):
    """Every text below a localization, plural forms included."""
    if isinstance(node, dict):
        for name, child in node.items():
            if name == "value" and isinstance(child, str):
                yield child
            else:
                yield from values(child)


def check_catalogue(path, strings):
    for key, entry in strings.items():
        localizations = entry.get("localizations", {})
        if entry.get("shouldTranslate", True):
            for language in ("de", "en"):
                if not any(values(localizations.get(language, {}))):
                    yield f"{path}: {key}: no text for {language}"
        for language, localization in localizations.items():
            if any(DASH.search(text) for text in values(localization)):
                yield f"{path}: {key} ({language}): dash between words"


def check_keys(root, folder, known):
    for source in sorted((root / folder).rglob("*.swift")):
        for number, line in enumerate(source.read_text().splitlines(), 1):
            if NO_TEXT.search(line) or line.lstrip().startswith("//"):
                continue
            for key in KEY.findall(line):
                if key not in known:
                    yield f"{source.relative_to(root)}:{number}: {key} is in no catalogue"


def main():
    root = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else ".")
    problems = []
    for folder, paths in CATALOGUES.items():
        known = set()
        for path in paths:
            strings = json.loads((root / path).read_text())["strings"]
            known |= {key.split(" ")[0] for key in strings}
            problems += check_catalogue(path, strings)
        problems += check_keys(root, folder, known)
    print("\n".join(problems), end="\n" if problems else "")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
