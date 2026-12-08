# Adapted from https://tangled.org/neoney.tngl.sh/nixus/tree/2c3a5ed12a8eb21384b21ae9feba21d9737a67e1
{
  lib,
  appimageTools,
  callPackage,
  fetchurl,
}:
let
  pname = "epic-games-launcher";
  inherit (lib.importJSON ./manifest.json) version hash;
  src = fetchurl {
    inherit hash;
    url = "https://content-download-egs.distro.on.epicgames.com/Builds/EGLv2/${
      lib.replaceStrings [ "+" ] [ "%2B" ] version
    }/Linux/EpicGamesLauncher-x86_64.AppImage";
  };
  contents = appimageTools.extract { inherit pname version src; };
in
appimageTools.wrapType2 {
  inherit pname version src;

  passthru.updateScript = callPackage ./update.nix { };

  # The bundled Proton entry point uses Python and Wine uses GnuTLS.
  extraPkgs = pkgs: [
    pkgs.python3
    pkgs.gnutls
  ];

  extraInstallCommands = ''
    install -Dm644 ${contents}/epic-games-launcher.desktop "$out/share/applications/epic-games-launcher.desktop"
    substituteInPlace "$out/share/applications/epic-games-launcher.desktop" \
      --replace-fail 'Exec=EpicGamesLauncher' 'Exec=epic-games-launcher'
    cp -r ${contents}/usr/share/icons "$out/share/"
  '';

  meta = {
    description = "Epic Games Launcher for Linux";
    homepage = "https://store.epicgames.com";
    license = lib.licenses.unfree;
    mainProgram = "epic-games-launcher";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
  };
}
