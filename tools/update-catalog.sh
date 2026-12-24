#!/bin/sh
# Resolve catalog/sources.json to TrollStoreLite/Resources/catalog.json: one entry per project whose newest
# release carries a matching .ipa published by the project itself. The rest are reported and left out.
set -eu
cd "$(dirname "$0")/.."
out=TrollStoreLite/Resources/catalog.json
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
: > "$tmp/apps"
count=$(jq length catalog/sources.json)
i=0
while [ "$i" -lt "$count" ]; do
    jq ".[$i]" catalog/sources.json > "$tmp/source"
    repo=$(jq -r .repo "$tmp/source")
    i=$((i + 1))
    if ! gh api "repos/$repo/releases?per_page=15" > "$tmp/releases"; then
        echo "skipped $repo: no releases could be read" >&2
        continue
    fi
    jq -c --slurpfile s "$tmp/source" '
        $s[0] as $src
        | [.[] | select(.draft | not) | select(.prerelease | not) | . as $r
           | .assets[] | select(.name | test($src.asset))
           | {name: $src.name, category: $src.category, symbol: $src.symbol, summary: $src.summary,
              version: $r.tag_name, size: .size, url: .browser_download_url,
              homepage: (.browser_download_url | split("/releases/")[0])}]
        | first // empty' "$tmp/releases" > "$tmp/app"
    if [ -s "$tmp/app" ]; then
        cat "$tmp/app" >> "$tmp/apps"
        jq -r '"kept    \(.name) \(.version) \(.size) \(.url)"' "$tmp/app" >&2
    else
        echo "skipped $repo: no matching .ipa in its releases" >&2
    fi
done
[ -s "$tmp/apps" ] || { echo "no app was resolved: $out is unchanged" >&2; exit 1; }
jq -s '{version: 1, apps: sort_by(.category, .name)}' "$tmp/apps" > "$out"
