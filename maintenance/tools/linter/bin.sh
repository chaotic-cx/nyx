#!/usr/bin/env bash
set -euo pipefail

# Generated files skipped by deadnix and the short-lambda check.
_gitattributes_nix() {
  awk -v attr="$1" '$1 ~ /\.nix$/ && $2 == attr { print $1 }' .gitattributes
}
shopt -s nullglob

_HAND_MAINTAINED=()
for _f in $(_gitattributes_nix -linguist-generated); do
  _HAND_MAINTAINED+=("$_f")
done

GENERATED_NIX=()
for _f in $(_gitattributes_nix linguist-generated); do
  [[ " ${_HAND_MAINTAINED[*]} " == *" $_f "* ]] || GENERATED_NIX+=("$_f")
done

shopt -u nullglob

treefmt --ci
statix check .
deadnix --fail . --exclude "${GENERATED_NIX[@]}"

_RG_GLOBS=(--glob '*.nix' --glob '!.git/**')
for _f in "${GENERATED_NIX[@]}"; do
  _RG_GLOBS+=(--glob "!/$_f")
done
if _SHORT_FILES=$(rg --hidden "${_RG_GLOBS[@]}" -P '[^\w"-\/\{](?!_?xs|_?id|_?[kvx]:)(_?[a-zA-Z_][a-zA-Z_-]?:)(?!\w)' .); then
  echo "Lambda parameters can't have two letters or less (except: x, xs, id, k, v):"
  echo "$_SHORT_FILES"
  exit 1
else
  _RG_STATUS=$?
  if [[ $_RG_STATUS != 1 ]]; then
    exit "$_RG_STATUS"
  fi
fi

prettier -c .
shfmt -l .

find . -type f -name '*.sh' -print0 | xargs -0 -r shellcheck -a
actionlint

tidy --show-body-only yes --mute MISSING_DOCTYPE -q -e README.md

echo "Finished successfully"
