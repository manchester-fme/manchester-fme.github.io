#!/usr/bin/env bash
# Download all issues of a GitHub repo that carry at least one of the labels
# "Reported", "Fixed" or "Confirmed" (case-insensitive, exact name match).
# Each issue is written to <outdir>/<number>.json with its comments merged in
# under "comments_data". An index.json summarises all downloaded issues.
#
# Usage (from the repo root): scripts/download_bugs.sh OWNER/REPO [OUTDIR]
# Requires: gh (authenticated), jq

set -euo pipefail

REPO="${1:?Usage: $0 OWNER/REPO [OUTDIR]}"
OUTDIR="${2:-bugs/${REPO//\//_}}"
LABELS='["reported","fixed","confirmed"]'

mkdir -p "$OUTDIR"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

echo "Fetching issues from $REPO ..."
gh api --paginate "repos/$REPO/issues?state=all&per_page=100" | jq -s 'add // []' > "$tmp/all.json"

echo "Fetching comments ..."
gh api --paginate "repos/$REPO/issues/comments?per_page=100" | jq -s 'add // []' > "$tmp/comments.json"

# Keep real issues (not PRs) with at least one matching label; attach comments.
jq --argjson want "$LABELS" --slurpfile c "$tmp/comments.json" '
  ($c[0] | group_by(.issue_url) | map({key: .[0].issue_url, value: .}) | from_entries) as $m
  | map(select(.pull_request | not)
        | select([.labels[].name | ascii_downcase] as $l | any($want[]; IN($l[]))))
  | sort_by(.number)
  | map(. + {comments_data: ($m[.url] // [])})
' "$tmp/all.json" > "$tmp/bugs.json"

# Clear old per-issue files so removed labels don't leave stale issues behind.
find "$OUTDIR" -maxdepth 1 -name '[0-9]*.json' -delete

count=$(jq 'length' "$tmp/bugs.json")
for i in $(seq 0 $((count - 1))); do
  jq ".[$i]" "$tmp/bugs.json" > "$tmp/one.json"
  num=$(jq '.number' "$tmp/one.json")
  mv "$tmp/one.json" "$OUTDIR/$num.json"
done

jq '[.[] | {number, title, state, html_url, created_at, closed_at,
            labels: [.labels[].name], comments: (.comments_data | length)}]' \
  "$tmp/bugs.json" > "$OUTDIR/index.json"

echo "Saved $count issues to $OUTDIR"
jq -r --argjson want "$LABELS" '
  [.[].labels[] | ascii_downcase | select(IN($want[]))] | group_by(.)
  | map("  \(.[0]): \(length)") | .[]' "$OUTDIR/index.json"
