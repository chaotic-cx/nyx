#!/usr/bin/env bash
set -euo pipefail

manifest="$_NYX_DIR/$_PKG_DIR/manifest.json"
tmp="$manifest.tmp"
trap 'rm -f "$tmp" "$tmp.next"' EXIT

jq '.subprojects = {}' "$manifest" >"$tmp"

pushd "$_LATEST_PATH" >/dev/null

wrap_type() {
  local line
  line=$(sed -n 's/^\[wrap-\([^]]*\)\]/\1/p' "$1" | head -1 | tr -d '\r')
  [ -n "$line" ] || {
    echo "invalid wrap file: $1" >&2
    exit 2
  }
  printf '%s' "$line"
}

wrap_value() {
  sed -n "s/^$2[[:space:]]*=[[:space:]]*\\(.*\\)/\\1/p" "$1" | head -1 | tr -d '\r'
}

to_sri() {
  local hash="$1"
  case "$hash" in
  sha256-*) printf '%s' "$hash" ;;
  *) nix hash to-sri --type sha256 "$hash" ;;
  esac
}

json_string() {
  local value="$1"
  value=${value//\\/\\\\}
  value=${value//\"/\\\"}
  value=${value//$'\t'/\\t}
  value=${value//$'\r'/\\r}
  value=${value//$'\n'/\\n}
  printf '%s' "$value"
}

for wrap in subprojects/*.wrap; do
  [ -f "$wrap" ] || {
    echo "no wrap files found in $_LATEST_PATH/subprojects" >&2
    exit 3
  }

  origin=$(basename "$wrap" .wrap)
  type=$(wrap_type "$wrap")
  dir=$(wrap_value "$wrap" directory)
  [ -n "$dir" ] || dir="$origin"

  case "$type" in
  file)
    source_url=$(wrap_value "$wrap" source_url)
    source_hash=$(wrap_value "$wrap" source_hash)
    [ -n "$source_url" ] || {
      echo "missing source_url: $origin" >&2
      exit 4
    }
    [ -n "$source_hash" ] || {
      echo "missing source_hash: $origin" >&2
      exit 4
    }
    source_hash=$(to_sri "$source_hash")

    src="{\"type\":\"file\",\"url\":\"$(json_string "$source_url")\",\"hash\":\"$(json_string "$source_hash")\"}"
    patch='{}'
    patch_url=$(wrap_value "$wrap" patch_url)
    patch_hash=$(wrap_value "$wrap" patch_hash)
    if [ -n "$patch_url" ] && [ -n "$patch_hash" ]; then
      patch_filename=$(wrap_value "$wrap" patch_filename)
      [ -n "$patch_filename" ] || {
        echo "missing patch_filename: $origin" >&2
        exit 4
      }
      patch_hash=$(to_sri "$patch_hash")
      patch="{\"url\":\"$(json_string "$patch_url")\",\"hash\":\"$(json_string "$patch_hash")\",\"filename\":\"$(json_string "$patch_filename")\"}"
    fi
    ;;
  git)
    url=$(wrap_value "$wrap" url)
    rev=$(wrap_value "$wrap" revision)
    [ -n "$url" ] && [ -n "$rev" ] || {
      echo "missing url/revision: $origin" >&2
      exit 4
    }
    hash=$(nix-prefetch-git --quiet --rev "$rev" "$url" | jq -r .hash)
    [ -n "$hash" ] && [ "$hash" != null ] || {
      echo "prefetch failed: $url@$rev" >&2
      exit 5
    }

    src="{\"type\":\"git\",\"url\":\"$(json_string "$url")\",\"rev\":\"$(json_string "$rev")\",\"hash\":\"$(json_string "$hash")\"}"
    patch='{}'
    ;;
  *)
    echo "unsupported wrap type '$type': $origin" >&2
    exit 2
    ;;
  esac

  jq \
    --arg org "$origin" \
    --arg dir "$dir" \
    --argjson src "$src" \
    --argjson patch "$patch" \
    '.subprojects[$org] = {directory: $dir} + $src +
       (if $patch == {} then {} else {patch: $patch} end)' \
    "$tmp" >"$tmp.next"
  mv "$tmp.next" "$tmp"
done

popd >/dev/null

missing=$(grep -rhoE "^[[:space:]]*[^#[:space:]].*subproject\(['\"][^'\"]+" --include=meson.build "$_LATEST_PATH" |
  sed -E "s/.*subproject\(['\"]//" | sort -u | while read -r name; do
    jq -e --arg name "$name" '.subprojects[$name] != null' "$tmp" >/dev/null || printf '%s\n' "$name"
  done)
[ -z "$missing" ] || {
  echo "subprojects without manifest entry:" >&2
  printf '  %s\n' "$missing" >&2
  exit 6
}

jq -e 'has("subprojects") and (.subprojects | type == "object")' "$tmp" >/dev/null || {
  echo "invalid manifest" >&2
  exit 7
}

mv "$tmp" "$manifest"
git add "$manifest"
