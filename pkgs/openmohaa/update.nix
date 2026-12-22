{
  writeShellScript,
  lib,
  coreutils,
  findutils,
  gnugrep,
  curl,
  jq,
  git,
  nix,
  nix-prefetch-git,
  moreutils,
}:
let
  path = lib.makeBinPath [
    coreutils
    curl
    findutils
    gnugrep
    jq
    moreutils
    git
    nix-prefetch-git
    nix
  ];
in
writeShellScript "update-openmohaa" ''
  set -euo pipefail

  PATH=${path}

  srcJson=pkgs/openmohaa/manifest.json

  AUTH_HEADER=()
  if [ -n "''${GITHUB_TOKEN:-}" ]; then
    AUTH_HEADER=(-H "Authorization: Bearer $GITHUB_TOKEN")
  elif [ -n "''${GH_TOKEN:-}" ]; then
    AUTH_HEADER=(-H "Authorization: Bearer $GH_TOKEN")
  fi

  localVersion=$(jq -r .version "$srcJson")
  latestTag=$(curl -fsS \
    "''${AUTH_HEADER[@]}" \
    https://api.github.com/repos/openmoh/openmohaa/releases/latest | jq .tag_name -r)

  [ "v$localVersion" == "$latestTag" ] && exit 0

  latestVersion=''${latestTag#v}

  latestHash=$(nix-prefetch-git --quiet \
      --rev "$latestTag" \
      "https://github.com/openmoh/openmohaa.git" |\
    jq -r .hash \
  )

  jq --arg version "$latestVersion" \
    --arg hash "$latestHash" \
    '.version = $version | .hash = $hash' \
    "$srcJson" | sponge "$srcJson"

  git add $srcJson
  git commit -m "openmohaa: $localVersion -> $latestVersion"
''
