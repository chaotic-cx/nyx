{
  final,
  final64 ? final,
  prev,
  gitOverride,
  ...
}:

let
  inherit (final.stdenv.hostPlatform) is32bit;

  packageCache = final64.callPackage ./package-cache-dir.nix { };

  venus-protocol = final64.fetchFromGitLab {
    domain = "gitlab.freedesktop.org";
    owner = "virgl";
    repo = "venus-protocol";
    rev = "v1.1.3";
    hash = "sha256-epSb26uLAbHYBDr+ju6rzFu4ozD/LUpRuou6hA/BFRM=";
  };
in
gitOverride (current: {
  newInputs =
    if final.stdenv.hostPlatform.isLinux then
      {
        wayland-protocols = final64.wayland-protocols_git;
      }
      // (
        if is32bit then
          with final64;
          {
            libdrm = libdrm32_git;
          }
        else
          with final;
          {
            libdrm = libdrm_git;
            # "all" includes earthqaic_experimental, whose qshim build needs a
            # LLVM + Hexagon cross-toolchain Nix doesn't provide for mesa.
            galliumDrivers = [
              "r300"
              "r600"
              "radeonsi"
              "crocus"
              "v3d"
              "vc4"
              "freedreno"
              "etnaviv"
              "i915"
              "nouveau"
              "svga"
              "tegra"
              "virgl"
              "lima"
              "panfrost"
              "llvmpipe"
              "softpipe"
              "iris"
              "zink"
              "d3d12"
              "asahi"
              "rocket"
              "ethosu"
            ];
          }
      )
    else
      { };

  nyxKey = if is32bit then "mesa32_git" else "mesa_git";
  prev = prev.mesa;

  manifestPath = "pkgs/mesa-git/manifest.json";
  fetcher = "fetchFromGitHub";
  fetcherData = {
    owner = "chaotic-cx";
    repo = "mesa-mirror";
  };
  withUpdateScript = !is32bit;

  # Matching the drvName length to use with replaceRuntime
  version = builtins.substring 0 (builtins.stringLength prev.mesa.version) current.rev;

  # Keep MESON_PACKAGE_CACHE_DIR in sync with new subprojects/*.wrap.
  withExtraUpdateCommands = final.writeShellScript "update-mesa-wraps" ''
    ${final.python3}/bin/python3 "$_NYX_DIR/$_PKG_DIR/update-wraps.py" "$_LATEST_PATH"
    git add "$_PKG_DIR/wraps.json"
  '';

  postOverride = prevAttrs: {
    # Filter out unsupported vulkan-layers and use current valid choices
    mesonFlags =
      builtins.filter (
        flag:
        builtins.match "-Dvulkan-layers=.*" flag == null
        && builtins.match "-Damdgpu-virtio=.*" flag == null
        && builtins.match "-Damd-options=.*" flag == null
      ) (prevAttrs.mesonFlags or [ ])
      ++ [ "-Dvulkan-layers=device-select,overlay,screenshot,vram-report-limit" ]
      # mesa renamed amdgpu-virtio to amd-options
      # valid choices are use-llvm and virtio
      ++ [ "-Damd-options=virtio" ];

    postUnpack = (prevAttrs.postUnpack or "") + ''
      rm source/subprojects/venus-protocol.wrap
      ln -s ${venus-protocol} source/subprojects/venus-protocol
    '';
    postPatch = (prevAttrs.postPatch or "") + ''
      export NIX_CFLAGS_COMPILE="$NIX_CFLAGS_COMPILE -I$PWD/include -Wno-error=format"
    '';
    env = (prevAttrs.env or { }) // {
      MESON_PACKAGE_CACHE_DIR = packageCache;
    };
  };
})
