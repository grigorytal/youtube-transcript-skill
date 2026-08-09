#!/usr/bin/env bash
# Search YouTube and return a clean, numbered list of candidate videos.
# Backed by yt-dlp — no API key, no quota.
#
# Usage:
#   search.sh "<query>" [count] [when]
#     query – free-text topic, quote it (any language, Cyrillic fine)
#     count – how many results (default 10)
#     when  – freshness window: today | week | month | year
#             omitted = YouTube relevance order, all time (fast path)
#
# Two modes:
#   * No window  → ytsearch, flat & fast. No upload dates (flat mode hides them).
#   * With window→ YouTube's native sp= date filter via the results URL.
#                  Slower (full extraction) but shows the real upload date,
#                  which is the whole point when you ask for fresh videos.
#
# ytsearchdate is NOT used: it's unsupported in the current yt-dlp build. The
# sp= filter is YouTube's own mechanism and is both reliable and richer.

set -euo pipefail

YTDLP="${YTDLP:-$(command -v yt-dlp || true)}"
[ -n "$YTDLP" ] || { echo "yt-dlp not found on PATH. Install it: brew install yt-dlp (macOS) or pipx install yt-dlp." >&2; exit 1; }

QUERY="${1:-}"
COUNT="${2:-10}"
WHEN="${3:-}"

[ -n "$QUERY" ] || { echo "usage: search.sh \"<query>\" [count] [today|week|month|year]" >&2; exit 1; }

# YouTube sp= filter codes for "upload date within <window>".
case "$WHEN" in
  "")     SP="" ;;
  today)  SP="EgIIAg%253D%253D" ;;
  week)   SP="EgIIAw%253D%253D" ;;
  month)  SP="EgIIBA%253D%253D" ;;
  year)   SP="EgIIBQ%253D%253D" ;;
  *) echo "unknown window '$WHEN' — use: today | week | month | year" >&2; exit 1 ;;
esac

if [ -z "$SP" ]; then
  # Fast path: relevance, flat mode (no dates available).
  FMT=$'%(title)s\t%(id)s\t%(channel)s\t%(duration_string)s\t%(view_count)s\t'
  SOURCE="ytsearch${COUNT}:${QUERY}"
  FLAT="--flat-playlist"
else
  # Date-windowed: hit YouTube's results URL with the sp filter, full extract
  # so the real upload date shows. URL-encode the query.
  ENC="$(python3 -c 'import sys,urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$QUERY")"
  FMT=$'%(title)s\t%(id)s\t%(channel)s\t%(duration_string)s\t%(view_count)s\t%(upload_date)s'
  SOURCE="https://www.youtube.com/results?search_query=${ENC}&sp=${SP}"
  FLAT=""
fi

# shellcheck disable=SC2086
"$YTDLP" $FLAT --ignore-errors --no-warnings --playlist-end "$COUNT" \
  --print "$FMT" "$SOURCE" 2>/dev/null |
awk -F'\t' '
  function human(n) {
    if (n == "NA" || n == "") return "?"
    if (n >= 1000000) return sprintf("%.1fM", n/1000000)
    if (n >= 1000)    return sprintf("%.0fK", n/1000)
    return n
  }
  function nz(s) { return (s == "NA" || s == "") ? "?" : s }
  function isodate(d) {
    if (d == "NA" || d == "" || length(d) != 8) return ""
    return "  ·  " substr(d,1,4)"-"substr(d,5,2)"-"substr(d,7,2)
  }
  {
    i++
    printf "%d. %s\n", i, $1
    printf "   %s · %s · %s views%s\n", nz($3), nz($4), human($5), isodate($6)
    printf "   https://youtube.com/watch?v=%s\n\n", $2
  }
  END { if (i == 0) print "No results." }
'
