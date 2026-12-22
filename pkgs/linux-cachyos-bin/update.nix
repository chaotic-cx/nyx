{
  repo,
  lib,
  writeShellScript,
  bash,
  coreutils,
  curl,
  diffutils,
  findutils,
  gawk,
  git,
  gnutar,
  jq,
  kmod,
  nix,
  zstd,
}:
let
  path = lib.makeBinPath [
    coreutils
    curl
    diffutils
    findutils
    gawk
    git
    gnutar
    jq
    kmod
    nix
    zstd
  ];
in
writeShellScript "update-linux-cachyos-eac-bin" ''
  set -euo pipefail
  export PATH=${path}
  exec ${lib.getExe bash} ${./update.sh} ${lib.escapeShellArg repo} "$@"
''
