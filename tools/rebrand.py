#!/usr/bin/env python3
"""Translates Henge's names to iOSMac's, in file names and in text.

iOSMac began as a fork of Henge (https://github.com/Leviidev/Henge). Its files and symbols were renamed with these
rules, so the same rules turn a Henge patch into one that applies here:

    git -C ../Henge format-patch -1 --stdout COMMIT | python3 tools/rebrand.py | git am -3

With --tree it renames the tracked files of the repository it is run in (how the fork itself was made).

What it leaves alone: links to Henge and to its forks, and the files in SKIP.
"""
import os
import re
import subprocess
import sys

# Kept as they are: credits have to keep pointing at the people and projects they credit.
KEEP = re.compile(
    r"(?:https?://)?(?:github\.com|raw\.githubusercontent\.com|api\.github\.com/repos)/[\w.-]+/Henge\b[^\s)\"'<>]*"
    r"|\bLeviidev/Henge\b"
    r"|\bdev\.itslevii\.henge\b"
)

RULES = [
    (re.compile(r"\b([Aa]) (?=[Hh]enge)"), r"\1n "),   # a Henge folder -> an iOSMac folder
    (re.compile(r"HENGEVM"), "IOSMACVM"),
    (re.compile(r"HENGE"), "IOSMAC"),
    (re.compile(r"HengeVM"), "iOSMacVM"),
    (re.compile(r"Henge(?=[A-Z][A-Za-z])"), "IOSMac"),  # HengeLog -> IOSMacLog
    (re.compile(r"Henge"), "iOSMac"),
    (re.compile(r"henge"), "iosmac"),
]


def translate(text):
    out, at = [], 0
    for m in KEEP.finditer(text):
        out.append(_apply(text[at:m.start()]))
        out.append(m.group(0))
        at = m.end()
    out.append(_apply(text[at:]))
    return "".join(out)


def _apply(text):
    for pattern, new in RULES:
        text = pattern.sub(new, text)
    return text


# Whole files about Henge itself, or not ours to edit.
SKIP = {"LICENSE", "NOTICE", "CREDITS.md", "tools/rebrand.py", "tests/test_rebrand.py", "ios/iOSMac/Resources/legal/NOTICE.txt"}


def tree():
    files = subprocess.run(["git", "ls-files", "-z"], check=True, capture_output=True).stdout.decode().split("\0")
    for path in filter(None, files):
        if path in SKIP or os.path.islink(path):
            continue
        with open(path, "rb") as f:
            data = f.read()
        if b"\0" not in data:
            try:
                new = translate(data.decode("utf-8")).encode("utf-8")
            except UnicodeDecodeError:
                new = data
            if new != data:
                with open(path, "wb") as f:
                    f.write(new)
        moved = translate(path)
        if moved != path:
            os.makedirs(os.path.dirname(moved) or ".", exist_ok=True)
            subprocess.run(["git", "mv", path, moved], check=True)


def main():
    if sys.argv[1:] == ["--tree"]:
        tree()
    elif not sys.argv[1:]:
        sys.stdin.reconfigure(errors="surrogateescape", newline="")
        sys.stdout.reconfigure(errors="surrogateescape", newline="")
        sys.stdout.write(translate(sys.stdin.read()))
    else:
        raise SystemExit(__doc__)


if __name__ == "__main__":
    main()
