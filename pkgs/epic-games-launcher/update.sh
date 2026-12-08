#!/usr/bin/env bash
# Adapted from https://raw.githubusercontent.com/AlephNought0/Faery/refs/heads/main/pkgs/epic-games-launcher/update.sh
set -euo pipefail

repo=$(git rev-parse --show-toplevel)
manifest=pkgs/epic-games-launcher/manifest.json
cd "$repo"

if ! git diff --quiet -- "$manifest" || ! git diff --cached --quiet -- "$manifest"; then
  echo "epic-games-launcher: manifest has uncommitted changes" >&2
  exit 1
fi

encoded=$(curl -fsSI https://launcher-public-service-prod06.ol.epicgames.com/launcher/api/installer/download/EpicGamesLauncher-x86_64.AppImage |
  tr -d '\r' |
  sed -nE 's|^location: .*/Builds/EGLv2/([^/]+)/Linux/.*|\1|ip')
latest=$(printf '%s' "$encoded" | sed 's/%2[bB]/+/g')
if [[ ! $latest =~ ^[0-9]+\.[0-9]+\.[0-9]+\+g[[:xdigit:]]+$ ]]; then
  echo "epic-games-launcher: invalid version in Epic's redirect: $latest" >&2
  exit 1
fi
current=$(jq -er .version "$manifest")
if [[ $latest == "$current" ]]; then
  echo "epic-games-launcher: already at $current"
  exit 0
fi

url="https://content-download-egs.distro.on.epicgames.com/Builds/EGLv2/$encoded/Linux/EpicGamesLauncher-x86_64.AppImage"
hash=$(nix store prefetch-file --json "$url" | jq -er .hash)
tmp=$(mktemp "${manifest}.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
jq --arg version "$latest" --arg hash "$hash" '.version = $version | .hash = $hash' "$manifest" >"$tmp"
chmod --reference="$manifest" "$tmp"
mv "$tmp" "$manifest"
git commit --only -m "epic-games-launcher: $current -> $latest" -- "$manifest"
