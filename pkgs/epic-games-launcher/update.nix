{
  lib,
  bash,
  coreutils,
  curl,
  git,
  gnused,
  jq,
  nix,
  writeShellScript,
}:
writeShellScript "update-epic-games-launcher" ''
  export PATH=${
    lib.makeBinPath [
      coreutils
      curl
      git
      gnused
      jq
      nix
    ]
  }:$PATH
  exec ${lib.getExe bash} ${./update.sh} "$@"
''
