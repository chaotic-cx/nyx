{
  final,
  prev,
  gitOverride,
  ...
}:

gitOverride (
  let
    inherit (final.stdenv.hostPlatform) is32bit;

    # yaml-cpp 0.9.0 truncates dragonbox's 64-bit significand to `size_t` on 32-bit platforms.
    yaml-cpp =
      if is32bit then
        final.yaml-cpp.overrideAttrs (old: {
          postPatch = (old.postPatch or "") + ''
            substituteInPlace src/fptostring.cpp \
              --replace-fail 'size_t value' 'uint64_t value'
          '';
        })
      else
        final.yaml-cpp;
  in
  {
    nyxKey = if is32bit then "mangohud32_git" else "mangohud_git";
    prev = prev.mangohud;

    manifestPath = "pkgs/mangohud-git/manifest.json";
    fetcher = "fetchFromGitHub";
    fetcherData = {
      owner = "flightlessmango";
      repo = "MangoHud";
    };
    ref = "master";
    withUpdateScript = !is32bit;

    withExtraUpdateCommands = final.writeShellScript "update-mangohud-wraps" ''
      PATH="$PATH:${final.jq}/bin:${final.nix-prefetch-git}/bin"
      ${builtins.readFile ./extra-update.sh}
    '';

    postOverride = prevAttrs: {
      doCheck = !is32bit;

      mesonFlags = (prevAttrs.mesonFlags or [ ]) ++ [
        "-Dbasu:audit=disabled"
      ];

      nativeBuildInputs = (prevAttrs.nativeBuildInputs or [ ]) ++ [
        final.wayland-scanner
        final.gperf
        final.getent
      ];

      buildInputs = (prevAttrs.buildInputs or [ ]) ++ [
        final.vulkan-loader
        final.vk-bootstrap
        final.libdrm
        final.libgbm
        final.systemdLibs
        final.libcap
        final.libxcb
        final.libxi
        yaml-cpp
        final.wayland-protocols
        final.wlr-protocols
      ];

      patches = builtins.filter (
        patch:
        let
          name = patch.name or (baseNameOf (toString patch));
        in
        builtins.match ".*preload-nix-workaround.*" name == null
      ) (prevAttrs.patches or [ ]);

      postUnpack = "";
      env = (prevAttrs.env or { }) // {
        MESON_PACKAGE_CACHE_DIR = final.callPackage ./package-cache.nix { };
      };

      # Completely override postPatch to avoid version mismatches and conflicts.
      # nixpkgs' preload patch does not apply to master.
      postPatch = ''
        # Upstream uses XInput2 in mangoapp but forgot to link xi_dep; make optional to avoid build failure.
        substituteInPlace meson.build \
          --replace-fail "xi_dep = dependency('xi')" "xi_dep = dependency('xi', required: false)"

        # Fix spdlog and fmt includes for system spdlog/fmt
        substituteInPlace mangohud-next/server/metrics/metrics.cpp \
          --replace-fail '<spdlog/fmt/bundled/' '<fmt/'

        substituteInPlace mangohud-next/client/wayland.cpp \
          --replace-fail '#include "wayland.h"' '#include "wayland.h"
        #include <fmt/ranges.h>'

        # preload-nix-workaround.patch
        substituteInPlace bin/mangohud.in \
          --replace-fail '@ld_libdir_mangohud@@mangohud_lib_name@' '@mangohud_lib_name@'

        sed -i '2i export LD_LIBRARY_PATH="@libraryPath@''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"\nexport XDG_DATA_DIRS="@dataDir@''${XDG_DATA_DIRS:+:$XDG_DATA_DIRS}"' bin/mangohud.in

        # Re-apply the substituteInPlace logic from nixpkgs but with correct version context
        substituteInPlace bin/mangohud.in \
          --subst-var-by libraryPath ${
            final.lib.makeSearchPath "lib/mangohud" (
              [
                (placeholder "out")
              ]
              ++ final.lib.optional final.stdenv.hostPlatform.isx86_64 final.pkgsi686Linux.mangohud
            )
          } \
          --subst-var-by version "${prevAttrs.version}" \
          --subst-var-by dataDir ${placeholder "out"}/share
      '';
    };
  }
)
