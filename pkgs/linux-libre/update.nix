{
  lib,
  writeShellScript,
  coreutils,
  curl,
  gawk,
  git,
  gnugrep,
  gnupg,
  jq,
  nix,
}:
let
  path = lib.makeBinPath [
    coreutils
    curl
    gawk
    git
    gnugrep
    gnupg
    jq
    nix
  ];
in
writeShellScript "update-linux-libre" ''
  set -euo pipefail
  PATH=${path}

  dryRun=false
  if [[ "''${1:-}" == "--dry-run" ]]; then
    dryRun=true
  fi

  manifest=pkgs/linux-libre/manifest.json
  releases=https://linux-libre.fsfla.org/pub/linux-libre/releases

  # Primary key of "Freedo" (the linux-libre project),
  # see https://www.fsfla.org/selibre/linux-libre/download/SIGNING-KEY
  signingKeyFingerprint=474402C8C582DAFBE389C427BCB7CF877E7D47A7

  localTag=$(jq -r .tag "$manifest")

  # Release candidates are named like 7.4-rc7-gnu and are skipped by the pattern.
  latestTag=$(
    curl -fsSL "$releases/" \
      | grep -oP 'href="\K[0-9]+(\.[0-9]+)+-gnu[0-9]*(?=/")' \
      | sort -V \
      | tail -n 1
  )
  latestVersion=''${latestTag%%-gnu*}

  if [[ "$localTag" == "$latestTag" ]]; then
    echo "linux-libre is up to date at $localTag"
    exit 0
  fi

  tarball="linux-libre-$latestTag.tar.xz"

  workDir=$(mktemp -d)
  trap 'rm -rf "$workDir"' EXIT
  gnupgHome="$workDir/gnupg"
  mkdir -m 700 "$gnupgHome"

  curl -fsSL "https://linux-libre.fsfla.org/pub/linux-libre/SIGNING-KEY" | gpg --homedir "$gnupgHome" --quiet --import
  curl -fsSL -o "$workDir/$tarball" "$releases/$latestTag/$tarball"
  curl -fsSL -o "$workDir/$tarball.sign" "$releases/$latestTag/$tarball.sign"

  # A good signature from any key in the keyring is not enough, so match the primary key.
  signedBy=$(
    gpg --homedir "$gnupgHome" --status-fd 1 --verify "$workDir/$tarball.sign" "$workDir/$tarball" 2>/dev/null \
      | awk '$2 == "VALIDSIG" { print $NF }'
  )
  if [[ "$signedBy" != "$signingKeyFingerprint" ]]; then
    echo "$tarball is not signed by $signingKeyFingerprint (got: '$signedBy')" >&2
    exit 1
  fi

  tarballBase16Hash=$(nix-hash --flat --type sha256 "$workDir/$tarball")
  latestHash=$(nix-hash --to-sri --type sha256 "$tarballBase16Hash")

  if [[ "$dryRun" == true ]]; then
    echo "would update linux_libre: $localTag -> $latestTag ($latestHash)"
    exit 0
  fi

  jq \
    --arg version "$latestVersion" \
    --arg tag "$latestTag" \
    --arg hash "$latestHash" \
    '.version = $version | .tag = $tag | .hash = $hash' \
    "$manifest" > "$workDir/manifest.json"
  cp "$workDir/manifest.json" "$manifest"

  git commit --only -m "linux_libre: $localTag -> $latestTag" -- "$manifest"
''
