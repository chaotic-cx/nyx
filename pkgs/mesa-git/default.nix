{
  final,
  final64 ? final,
  prev,
  gitOverride,
  nyxUtils,
  ...
}:

let
  inherit (final.stdenv.hostPlatform) is32bit;
  inherit (final.lib) pipe;
  inherit (nyxUtils) removeByPrefixes removeByName mapWhenPrefix;

  packageCache = final64.callPackage ./package-cache-dir.nix { };

  venus-protocol = final64.fetchFromGitLab {
    domain = "gitlab.freedesktop.org";
    owner = "virgl";
    repo = "venus-protocol";
    rev = "v1.1.3";
    hash = "sha256-epSb26uLAbHYBDr+ju6rzFu4ozD/LUpRuou6hA/BFRM=";
  };

  # Mesa master requires directx-headers >= 1.620.2
  directxHeadersVersion = "1.621.0";
  directxHeadersFor =
    pkgs:
    pkgs.directx-headers.overrideAttrs (_prevAttrs: {
      version = directxHeadersVersion;
      src = pkgs.fetchFromGitHub {
        owner = "microsoft";
        repo = "DirectX-Headers";
        rev = "v${directxHeadersVersion}";
        hash = "sha256-UaacWxnjBZ+k3NsWF4iUp1DaCNmDEIEZWGOXadl3eMw=";
      };
      __intentionallyOverridingVersion = true;
    });
in
gitOverride (current: {
  newInputs =
    if final.stdenv.hostPlatform.isLinux then
      {
        wayland-protocols = final64.wayland-protocols_git;
        directx-headers = directxHeadersFor final;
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
    patches = removeByName "e47f53b945d1e9e1fe1d1ed617835c9d7aa0d470.diff" prevAttrs.patches;
    # Filter out unsupported vulkan-layers and use current valid choices
    mesonFlags =
      pipe (prevAttrs.mesonFlags or [ ]) [
        (removeByPrefixes [
          "-Dvulkan-layers="
          "-Damdgpu-virtio="
          "-Damd-options="
        ])
        (mapWhenPrefix "-Dvulkan-drivers=" (
          builtins.replaceStrings
            [
              # Nixpkgs currently picks "gfxstream" which was dropped
              "gfxstream,"
              # Panfrost is failing to build with `'swizzle' may be used uninitialized`
              "panfrost,"
            ]
            [ "" "" ]
        ))
      ]
      ++ [
        # drops intel-nullhw
        "-Dvulkan-layers=device-select,overlay,screenshot,vram-report-limit"
        # mesa renamed amdgpu-virtio to amd-options
        # valid choices are use-llvm and virtio
        "-Damd-options=virtio"
      ];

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
