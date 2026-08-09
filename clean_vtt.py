#!/usr/bin/env python3
"""Convert a YouTube .vtt subtitle file into clean plain text.

Strips WEBVTT headers, cue timestamps, inline tags, and the rolling
duplicate lines that auto-generated captions produce.
"""
import sys
import re
import html

TS = re.compile(r"^\d{2}:\d{2}:\d{2}\.\d{3} -->")
TAG = re.compile(r"<[^>]+>")


def clean(path: str) -> str:
    raw = open(path, encoding="utf-8").read()
    out, last = [], None
    for ln in raw.splitlines():
        if ln.startswith(("WEBVTT", "Kind:", "Language:")):
            continue
        if TS.search(ln) or not ln.strip() or ln.strip().isdigit():
            continue
        c = html.unescape(TAG.sub("", ln))
        c = re.sub(r"\s*>>\s*", " ", c)  # speaker-change markers in auto-subs
        c = re.sub(r"\s+", " ", c).strip()
        if not c or c == last:
            continue
        # drop lines that are a prefix of the previous (rolling-window dupes)
        if last and last.endswith(c):
            continue
        out.append(c)
        last = c
    return " ".join(out)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        sys.exit("usage: clean_vtt.py <file.vtt>")
    print(clean(sys.argv[1]))
