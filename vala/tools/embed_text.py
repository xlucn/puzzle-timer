#!/usr/bin/env python3
"""Embed a UTF-8 text file as a Vala string constant.

`platform/meta.vala` parses the changelog for the About dialog's release
notes, and a packaged binary must not depend on a data file for that. Vala has
no `include_str!`, so Meson runs this at configure/build time and the result is
compiled in.

Usage: embed_text.py INPUT CONSTANT_NAME OUTPUT
"""

import sys


def main() -> int:
    source, name, output = sys.argv[1:4]
    with open(source, encoding="utf-8") as handle:
        text = handle.read()

    escaped = (
        text.replace("\\", "\\\\")
        .replace('"', '\\"')
        .replace("\n", "\\n")
        .replace("\r", "\\r")
        .replace("\t", "\\t")
    )

    with open(output, "w", encoding="utf-8") as handle:
        handle.write("// Generated from %s; do not edit.\n" % source)
        handle.write('public const string %s = "%s";\n' % (name, escaped))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
