#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# SPDX-FileCopyrightText: 2026 Bodo Steffen
# Additional terms under GPL-3.0 section 7: see SUPPLEMENTAL-TERMS.txt
"""Fails when a function nests or reads too deep.

SwiftLint counts branches, not how deep they sit. This check adds two limits
per function: at most MAX_NESTING control structures inside each other, and a
reading effort of at most MAX_EFFORT. The effort follows Cognitive Complexity:
a branch or loop costs 1 plus the depth it sits at, `else`, `guard` and every
change between `&&` and `||` cost 1. It is an estimate from the text, without
a Swift parser.

    scripts/check-nesting.py [DIRECTORY ...]
"""

import re
import sys
from pathlib import Path

MAX_NESTING = 4
MAX_EFFORT = 15
SHIPPING_CODE = ["App", "Extensions", "Packages"]
SKIPPED_FOLDERS = {".build", "Tests"}

# Comments and strings, longest form first, so their content is not counted.
NOT_CODE = re.compile(r'/\*.*?\*/|//[^\n]*|""".*?"""|"(?:\\.|[^"\\\n])*"', re.S)
TOKEN = re.compile(
    r"(?<![.\w`])(?:func\s+(?P<name>[^\s(<]+)|(?P<init>init)\b(?=[?!]?\s*[(<])"
    r"|(?P<word>if|for|while|switch|catch|repeat|else|guard)\b(?!\s*:))"
    r"|(?P<mark>[{}]|&&|\|\|)"
)


class Function:
    def __init__(self, name, line, depth):
        self.name, self.line, self.depth = name, line, depth
        self.nesting = self.effort = 0


def functions(source):
    """Yields every function of a Swift source with its two measures."""
    code = NOT_CODE.sub(lambda found: "\n" * found[0].count("\n"), source)
    blocks = []  # one entry per open brace: "function", "control" or "other"
    opened = []  # the functions around the current position
    upcoming, previous = "other", None
    named = None
    for token in TOKEN.finditer(code):
        text = token["name"] or token["init"] or token["word"] or token["mark"]
        if token["name"] or token["init"]:
            named = (text, code.count("\n", 0, token.start()) + 1)
            upcoming = "function"
        elif text == "{":
            blocks.append(upcoming)
            if upcoming == "function":
                opened.append(Function(*named, len(blocks)))
            elif opened:
                inside = blocks[opened[-1].depth :].count("control")
                opened[-1].nesting = max(opened[-1].nesting, inside)
            upcoming = "other"
        elif text == "}" and blocks:
            if opened and opened[-1].depth == len(blocks):
                yield opened.pop()
            blocks.pop()
        elif opened:
            depth = blocks[opened[-1].depth :].count("control")
            opened[-1].effort += cost(text, previous, depth)
            upcoming = block_after(text, upcoming)
        previous = text


def cost(text, previous, depth):
    if text in ("&&", "||"):
        return int(text != previous)
    if text == "else":
        return int(previous != "guard")
    if text == "guard":
        return 1
    return 0 if previous == "else" else 1 + depth


def block_after(text, upcoming):
    """The kind of block the next brace opens."""
    if text == "guard":
        return "guard"
    if text in ("&&", "||") or (text == "else" and upcoming == "guard"):
        return upcoming if text != "else" else "other"
    return "control"


def main(folders):
    failures = 0
    for path in sorted(p for folder in folders for p in Path(folder).rglob("*.swift")):
        if SKIPPED_FOLDERS.intersection(path.parts):
            continue
        for function in functions(path.read_text(encoding="utf-8")):
            if function.nesting > MAX_NESTING or function.effort > MAX_EFFORT:
                failures += 1
                print(
                    f"{path}:{function.line}: {function.name} nests {function.nesting} deep "
                    f"(limit {MAX_NESTING}), reading effort {function.effort} (limit {MAX_EFFORT})"
                )
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:] or SHIPPING_CODE))
