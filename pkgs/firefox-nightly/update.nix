{
  lib,
  coreutils,
  curl,
  gawk,
  git,
  gnugrep,
  jq,
  nix,
  writeShellScript,
}:

let
  path = lib.makeBinPath [
    coreutils
    curl
    gawk
    git
    gnugrep
    jq
    nix
  ];
in
writeShellScript "firefox-nightly-update" (
  ''
    export PATH="${path}:''${PATH}"
  ''
  + builtins.readFile ./update.sh
)
