{
  lib,
  stdenv,
  callPackage,
  cmake,
  ninja,
  pkg-config,
  zig_0_17,
  bzip2,
  expat,
  fontconfig,
  freetype,
  glslang,
  harfbuzz,
  libGL,
  libpng,
  libxml2,
  oniguruma,
  simdutf,
  spirv-cross,
  zlib,
  libxcb,
  libxkbcommon,
  wayland,
  kdePackages,
  ncurses,
}:

stdenv.mkDerivation (finalAttrs: {
  pname = "qhostty";
  version = "unstable";

  deps = callPackage ./deps.nix {
    name = "qhostty-cache-${finalAttrs.version}";
    inherit zig_0_17;
  };

  nativeBuildInputs = [
    ncurses
    cmake
    ninja
    pkg-config
    zig_0_17
    kdePackages.qttools
    kdePackages.wrapQtAppsHook
  ];

  buildInputs = [
    bzip2
    expat
    fontconfig
    freetype
    glslang
    harfbuzz
    libGL
    libpng
    libxml2
    oniguruma
    simdutf
    spirv-cross
    zlib
    libxcb
    libxkbcommon
    wayland
    kdePackages.qtbase
    kdePackages.qtmultimedia
    kdePackages.layer-shell-qt
    kdePackages.kwindowsystem
    kdePackages.kglobalaccel
    kdePackages.kio
    kdePackages.knotifications
    kdePackages.kparts
    kdePackages.kcolorscheme
    kdePackages.plasma-activities
    kdePackages.purpose
  ];

  dontUseZigBuild = true;
  dontUseZigInstall = true;
  dontUseZigCheck = true;

  cmakeDir = "../qt";

  cmakeFlags = [
    (lib.cmakeFeature "QHOSTTY_ZIG_SYSTEM_DIR" "${finalAttrs.deps}")
    (lib.cmakeFeature "QHOSTTY_GHOSTTY_OPTIMIZE" "ReleaseFast")
    (lib.cmakeFeature "QHOSTTY_GHOSTTY_CPU" "baseline")
    (lib.cmakeFeature "QHOSTTY_QT_PLUGIN_DIR" kdePackages.qtbase.qtPluginPrefix)
    (lib.cmakeBool "BUILD_TESTING" false)
  ];

  preConfigure = ''
    export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-cache"
  '';

  # The ssh-env/ssh-terminfo shell integration runs "$GHOSTTY_BIN_DIR/ghostty" +ssh.
  postInstall = ''
    ln -s qhostty "$out/bin/ghostty"
  '';

  meta = {
    description = "Native Qt 6 frontend for the Ghostty terminal core";
    homepage = "https://github.com/dr460nf1r3/qhostty";
    license = lib.licenses.mit;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "qhostty";
  };
})
