#!/usr/bin/env bash
# Pull a clean text transcript for any YouTube video/short.
# Usage: get_transcript.sh [--save] <youtube-url> [sub-langs]
#   --save     : write the transcript to a file NAMED AFTER THE VIDEO
#                (cache dir below) and print only a short summary + the path,
#                instead of dumping the whole transcript to stdout. Use this
#                when the agent will read the file — avoids the harness saving
#                big stdout under a random hash name.
#   sub-langs  : optional yt-dlp --sub-langs override. If omitted, the script
#                auto-detects the video's ORIGINAL language from YouTube
#                metadata (preferring the "-orig" track over auto-translations).
# Default (no --save): prints title/channel/url header, blank line, transcript.
# Exit 2 = no subtitles available.
set -euo pipefail

command -v yt-dlp >/dev/null 2>&1 || {
  echo "yt-dlp not found on PATH. Install it: brew install yt-dlp (macOS) or pipx install yt-dlp." >&2
  exit 1
}

SAVE=0
if [ "${1:-}" = "--save" ] || [ "${1:-}" = "-s" ]; then SAVE=1; shift; fi

URL="${1:?usage: get_transcript.sh [--save] <youtube-url> [sub-langs]}"
OVERRIDE="${2:-}"
HERE="$(cd "$(dirname "$0")" && pwd)"
CACHE="$HERE/.cache"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# One metadata call, each field on its own line (robust: a "|||" or any other
# character in the title can no longer corrupt the parse). Read portably so it
# works on macOS' stock bash 3.2 (no mapfile/readarray).
META="$(yt-dlp --skip-download \
  --print "%(title)s" --print "%(uploader)s" --print "%(language)s" --print "%(id)s" \
  "$URL" 2>/dev/null || true)"
{ IFS= read -r TITLE; IFS= read -r UPLOADER; IFS= read -r DET_LANG; IFS= read -r VID; } <<EOF
$META
EOF

# Decide which language to fetch.
if [ -n "$OVERRIDE" ]; then
  SUBLANGS="$OVERRIDE"        # caller forces a spec
else
  # Prefer YouTube's declared audio language; fall back to a Cyrillic-in-title
  # heuristic, then to English. (Title parsing is the weak fallback, not primary.)
  VLANG="$(python3 -c 'import sys,re; l=(sys.argv[1] or "").strip(); t=sys.argv[2]
print(l.split("-")[0] if l and l.upper()!="NA" else ("ru" if re.search(r"[А-Яа-яЁё]",t) else "en"))' "$DET_LANG" "$TITLE")"
  # Original track first, then plain code, then any variant of that language.
  SUBLANGS="${VLANG}-orig,${VLANG},${VLANG}.*"
fi

fetch() {
  yt-dlp --write-subs --write-auto-subs --sub-langs "$1" --sub-format vtt \
         --skip-download -o "$TMP/sub.%(ext)s" "$URL" >/dev/null 2>&1 || true
}

pick() {
  local v=""
  if [ -n "${VLANG:-}" ]; then
    v="$(ls "$TMP"/sub."$VLANG"-orig.vtt "$TMP"/sub."$VLANG".vtt 2>/dev/null | head -1 || true)"
  fi
  [ -z "$v" ] && v="$(ls "$TMP"/*.vtt 2>/dev/null | head -1 || true)"
  printf '%s' "$v"
}

fetch "$SUBLANGS"
VTT="$(pick)"

# Bounded fallback: detection missed but ru/en captions may still exist.
if [ -z "$VTT" ]; then
  fetch "en-orig,en,ru-orig,ru"
  VTT="$(pick)"
fi

if [ -z "$VTT" ]; then
  echo "NO_SUBTITLES: no captions found for this video. Try passing an explicit --sub-langs (e.g. \".*\")." >&2
  exit 2
fi

# Assemble header + cleaned transcript once, into a temp file.
OUT="$TMP/out.txt"
{
  [ -n "$TITLE" ] && printf '%s · %s\n%s\n\n' "$TITLE" "$UPLOADER" "$URL"
  python3 "$HERE/clean_vtt.py" "$VTT"
} > "$OUT"

if [ "$SAVE" = 1 ]; then
  mkdir -p "$CACHE"
  # Filesystem-safe filename from the title (+ video id for uniqueness/stability).
  SAFE="$(python3 -c 'import sys,re
t=(sys.argv[1] or "video").strip()
t=re.sub(r"[/\\\n\r\t]", " ", t)         # kill path separators / newlines
t=re.sub(r"\s+", " ", t).strip()[:120]    # collapse spaces, cap length
print(t or "video")' "$TITLE")"
  DEST="$CACHE/${SAFE} [${VID:-novid}].txt"
  cp "$OUT" "$DEST"
  LINES="$(grep -c '' "$OUT" || echo 0)"
  CHARS="$(wc -m < "$OUT" | tr -d ' ')"
  printf '%s · %s\n%s\nlang: %s · %s lines · %s chars\nsaved: %s\n' \
    "$TITLE" "$UPLOADER" "$URL" "${VLANG:-$OVERRIDE}" "$LINES" "$CHARS" "$DEST"
else
  cat "$OUT"
fi
