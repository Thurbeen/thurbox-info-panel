#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

demo=demo/record.sh
status=0

fail() {
  echo "FAIL: $*" >&2
  status=1
}

while IFS= read -r path; do
  fail "commits media, publish it as a release asset instead: $path"
done < <(git ls-files | grep -i -E '\.(png|jpe?g|gif|webp|bmp|tiff?|mp4|webm|mov|mkv|avi|cast)$|(^|/)(media|captures)/' || true)

if [ -f "$demo" ]; then
  grep -q -E '"theme": "doom"' "$demo" || fail "$demo does not set the thurbox theme to doom"
  while IFS= read -r hit; do
    fail "$demo reads the theme from a variable: $hit"
  done < <(grep -n -E '"theme": "%s"|\$\{?THEME' "$demo" || true)
fi

[ "$status" = 0 ] && echo "media: none committed, the demo records in doom"
exit "$status"
