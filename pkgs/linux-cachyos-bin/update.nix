{
  repo,
  writeShellApplication,
  fetchurl,
  curl,
  gnupg,
  gnutar,
  kmod,
  python3,
  sbsigntool,
  zstd,
}:
let
  extractIkconfig = fetchurl {
    url = "https://raw.githubusercontent.com/torvalds/linux/v7.3/scripts/extract-ikconfig";
    sha256 = "070020a9c5a0b9e6f7e24f5728073e8e62155be49133a9f3f37e8fc19230a9b1";
  };
in
writeShellApplication {
  name = "update-linux-cachyos-eac-bin";
  runtimeInputs = [
    curl
    gnupg
    gnutar
    kmod
    python3
    sbsigntool
    zstd
  ];
  text = ''
    exec python3 ${./update.py} ${repo} ${extractIkconfig} "$@"
  '';
}
