#!/usr/bin/env bash
# Aggregate the downloaded bug folders (bugs/<project>/index.json, created by
# scripts/download_bugs.sh) into _data/bug_stats.json, which the "Bugs Found" page
# (bugs.html) renders. Only counts are written, no issue text.
#
# Extra folders with an index.json (e.g. lean/) are counted as well, whatever
# their labels; they are merged into the chart of the project of the same
# repository. Issues present in several folders are counted once.
#
# Usage (from the repo root): scripts/bug_stats.sh [EXTRA_DIR ...]
#   default EXTRA_DIR: lean

set -euo pipefail

OUT=_data/bug_stats.json

EXTRA=("${@:-lean}")
extra_json=$(for d in "${EXTRA[@]}"; do [ -f "$d/index.json" ] && cat "$d/index.json"; done | jq -s 'add // []')

for idx in bugs/*/index.json; do
  repo=$(jq -r '.[0].html_url // "" | split("/issues/")[0]' "$idx")
  jq --arg project "$(basename "$(dirname "$idx")")" --arg repo "$repo" --argjson extra "$extra_json" '
    (. + [$extra[] | select(.html_url | startswith($repo + "/issues/"))])
    | unique_by(.html_url)
    |
    def has($l): any(.labels[]; ascii_downcase == $l);
    def counts: {total: length,
                 confirmed: map(select(has("confirmed"))) | length,
                 fixed:     map(select(has("fixed")))     | length};
    map(. + {target: ([.labels[] | select(startswith("target:")) | ltrimstr("target:")][0] // "other")})
    | {name: $project}
      + counts
      + {targets: (group_by(.target)
                   | map({name: .[0].target} + counts)
                   | sort_by(-.total, .name))}
  ' "$idx"
done | jq -s '{
  total:     (map(.total)     | add // 0),
  confirmed: (map(.confirmed) | add // 0),
  fixed:     (map(.fixed)     | add // 0),
  projects:  .
}' > "$OUT"

echo "Wrote $OUT"
jq -c '{total, confirmed, fixed}' "$OUT"
