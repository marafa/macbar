#!/usr/bin/env bash
# Point Casks/macbar.rb at the zip attached to release v<CFBundleShortVersionString>.
set -euo pipefail
cd "$(dirname "$0")/.."

version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Support/Info.plist)
tag="v${version}"

read -r zip api_url < <(gh release view "$tag" --json assets \
  --jq '.assets[] | select(.name | test("^MacBar-.*\\.zip$")) | "\(.name) \(.apiUrl)"')
[[ -n "${zip:-}" ]] || { echo "error: no MacBar zip on release $tag" >&2; exit 1; }
build=${zip#MacBar-${version}-}
build=${build%.zip}

sha=$(gh release download "$tag" --pattern '*.sha256' --output - | awk -v f="$zip" '$2 == f {print $1}')
[[ -n "$sha" ]] || { echo "error: no sha256 for $zip on release $tag" >&2; exit 1; }

sed -i.bak -E \
  -e "s|^(  version \").*(\")|\1${version},${build}\2|" \
  -e "s|^(  sha256 \").*(\")|\1${sha}\2|" \
  -e "s|^(  url \").*(\",)|\1${api_url}?version=#{version.csv.first}-#{version.csv.second}\2|" \
  Casks/macbar.rb
rm Casks/macbar.rb.bak
echo "Casks/macbar.rb -> ${version},${build}"
