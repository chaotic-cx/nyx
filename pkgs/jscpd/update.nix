{
  writeShellScript,
  lib,
  coreutils,
  curl,
  gawk,
  gnugrep,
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
    gawk
    gnugrep
    jq
    git
    nix
    nix-prefetch-git
    moreutils
  ];
in
writeShellScript "update-jscpd" ''
  set -euo pipefail

  PATH=${path}

  srcJson=pkgs/jscpd/manifest.json

  AUTH_HEADER=()
  if [ -n "''${GITHUB_TOKEN:-}" ]; then
    AUTH_HEADER=(-H "Authorization: Bearer $GITHUB_TOKEN")
  elif [ -n "''${GH_TOKEN:-}" ]; then
    AUTH_HEADER=(-H "Authorization: Bearer $GH_TOKEN")
  fi

  localVersion=$(jq -r .version "$srcJson")
  latestTag=$(curl -fsS \
    "''${AUTH_HEADER[@]}" \
    https://api.github.com/repos/kucherenko/jscpd/releases/latest | jq .tag_name -r)

  [ "v$localVersion" == "$latestTag" ] && exit 0

  latestVersion=''${latestTag#v}

  latestHash=$(nix-prefetch-git --quiet \
      --rev "$latestTag" \
      "https://github.com/kucherenko/jscpd.git" |\
    jq -r .hash \
  )

  jq --arg version "$latestVersion" \
    --arg hash "$latestHash" \
    --arg cargoHash "${lib.fakeHash}" \
    '.version = $version | .hash = $hash | .cargoHash = $cargoHash' \
    "$srcJson" | sponge "$srcJson"

  latestCargoHash=$(nix build --no-link .#jscpd.cargoDeps 2>&1 | grep "got:" | awk '{print $2}' || true)

  jq --arg cargoHash "$latestCargoHash" '.cargoHash = $cargoHash' "$srcJson" | sponge "$srcJson"

  git add $srcJson
  git commit -m "jscpd: $localVersion -> $latestVersion"
''
