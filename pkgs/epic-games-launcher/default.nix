# Adapted from https://tangled.org/neoney.tngl.sh/nixus/tree/2c3a5ed12a8eb21384b21ae9feba21d9737a67e1
{
  lib,
  appimageTools,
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

  # The bundled Proton entry point uses Python and Wine uses GnuTLS.
  # SDL3 is dynamically loaded by winebus via sdl2-compat.
  # libxkbcommon is required for controller support.
  extraPkgs = pkgs: [
    pkgs.python3
    pkgs.gnutls
    pkgs.sdl3
    pkgs.libxkbcommon
  ];

  # Backup any installed libxkbcommon.so libs so they can't shadow nix ones
  extraProfile = ''
    _egl_compat="''${XDG_DATA_HOME:-$HOME/.local/share}/com.epicgames.eglv2/compat/runtime"
    if [ -d "$_egl_compat" ]; then
      for _f in "$_egl_compat"/*/files/lib/*/libxkbcommon.so*; do
        case "$_f" in
          *.bak | *\*) continue ;;
          *) mv -f "$_f" "$_f.bak" 2>/dev/null || true ;;
        esac
      done
    fi
  '';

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
