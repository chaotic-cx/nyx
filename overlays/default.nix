# Conventions:
# - Sort packages in alphabetic order.
# - If the recipe uses `override` or `overrideAttrs`, then use callOverride, otherwise use `final`.
# - Composed names are separated with minus: `lan-mouse`
# - Versions/patches are suffixed with an underline: `mesa_git`, `libei_0_5`, `linux_hdr`

{
  flakes,
  nixpkgsExtraConfig ? { },
}:
final: prev:

let
  # Shortcuts
  inherit (flakes)
    ai-memory
    jovian
    niks3
    nixpkgs
    recomplauncher
    rust-overlay
    self
    ;
  inherit (final.stdenv.hostPlatform) system;
  selfOverlay = self.overlays.default;

  # Required to load manifest files.
  inherit (final.lib.trivial) importJSON warn;

  # Helps with renames
  renamed =
    oldName: newName: warn "Chaotic-Nyx's `${oldName}` was renamed to `${newName}`" final.${newName};

  # Our utilities/helpers.
  nyxUtils = import ../shared/utils.nix {
    inherit (final) lib;
    nyxOverlay = selfOverlay;
  };
  inherit (nyxUtils)
    markBroken
    multiOverride
    overrideDescription
    drvDropUpdateScript
    ;

  # Helps when calling .nix that will override packages.
  callOverride =
    path: attrs:
    import path (
      {
        inherit
          final
          flakes
          nyxUtils
          prev
          gitOverride
          rustPlatform_latest
          ;
      }
      // attrs
    );

  # Helps when calling .nix that will override i686-packages.
  callOverride32 =
    path: attrs:
    import path (
      {
        inherit flakes nyxUtils gitOverride;
        final = final.pkgsi686Linux;
        final64 = final;
        prev = prev.pkgsi686Linux;
      }
      // attrs
    );

  # Magic helper for _git packages.
  gitOverride = import ../shared/git-override.nix {
    inherit (final)
      lib
      callPackage
      fetchFromGitHub
      fetchFromGitLab
      fetchFromGitea
      ;
    inherit (final.rustPlatform) fetchCargoVendor;
    nyx = self;
    fetchRevFromGitHub = final.callPackage ../shared/github-rev-fetcher.nix { };
    fetchRevFromGitLab = final.callPackage ../shared/gitlab-rev-fetcher.nix { };
    fetchRevFromGitea = final.callPackage ../shared/gitea-rev-fetcher.nix { };
  };

  rustc_latest = rust-overlay.packages.${system}.rust;

  # Latest rust toolchain from Fenix
  rustPlatform_latest = final.makeRustPlatform {
    cargo = rustc_latest;
    rustc = rustc_latest;
  };

  # Too much variations
  cachyosPackages = callOverride ../pkgs/linux-cachyos { };
  cachyosBinPackages = final.callPackage ../pkgs/linux-cachyos-bin { };
  isCachyosSupported = cachyosPackages.cachyos-lto.recurseForDerivations or true;
  cachyosDrvDropUpdateScript = drv: if isCachyosSupported then drvDropUpdateScript drv else drv;
  isCachyosRCLatest = final.lib.versionOlder cachyosPackages.cachyos-gcc.kernel.version cachyosPackages.cachyos-rc.kernel.version;

  # Old rc directories stay on the linux-libre server after the final release,
  # so the rc flavor falls back to stable once stable reaches the rc's base version.
  libreRcKernel = callOverride ../pkgs/linux-libre { channel = "rc"; };
  isLibreRcLatest = final.lib.versionOlder final.linux_libre.version (
    builtins.head (final.lib.splitString "-rc" libreRcKernel.version)
  );

  # Microarch stuff
  makeMicroarchPkgs = import ../shared/make-microarch.nix {
    inherit
      nixpkgs
      final
      selfOverlay
      nixpkgsExtraConfig
      ;
  };

  # Required for 32-bit packages
  has32 = final.stdenv.hostPlatform.isLinux && final.stdenv.hostPlatform.isx86;

  # Required for kernel packages
  inherit (final.stdenv.hostPlatform) isLinux;

  # Apply Jovian overlay only on x86_64-linux
  jovian-chaotic =
    if final.stdenv.hostPlatform.isLinux && final.stdenv.hostPlatform.isx86_64 then
      let
        applied = nyxUtils.applyOverlay {
          overlay = jovian.overlays.default;
          replace = true;
          pkgs = prev;
        };
        base = applied.jovianPackages;
        buildable = final.lib.filterAttrs (
          _name: drv: !builtins.isFunction drv && (drv.type or "") == "derivation"
        ) base;
        # Helper to remove updateScript from a package
        removeUpdateScript =
          pkg:
          if (pkg.passthru.updateScript or null) != null then
            pkg.overrideAttrs (prev: {
              passthru = builtins.removeAttrs prev.passthru [ "updateScript" ];
            })
          else
            pkg;
        # Remove updateScript from all jovian-chaotic packages (they use nix-update incorrectly)
        jovianWithoutUpdateScript = builtins.mapAttrs (_k: removeUpdateScript) (
          builtins.removeAttrs buildable [ "docs" ]
        );
      in
      jovianWithoutUpdateScript
      // {
        linuxPackages_jovian = base.linuxPackages // {
          recurseForDerivations = false;
        };
        _description = "We cache Jovian-NixOS packages for you!";
      }
    else
      { };

  # Propagate hydraPlatforms
  wrapFirefoxForBuilder =
    pkg: args:
    (final.wrapFirefox pkg args).overrideAttrs (prevAttrs: {
      meta = prevAttrs.meta // {
        inherit (pkg.meta) hydraPlatforms;
      };
    });

  # wrapFirefox picks ffmpeg by comparing browser.version against Firefox versions,
  # which doesn't fit FireDragon's own versioning. 13.x is based on Gecko 157 (libavcodec 63)
  wrapFiredragon = final.wrapFirefox.override { ffmpeg_8 = final.ffmpeg_9; };
in
{
  inherit nyxUtils jovian-chaotic rustc_latest;

  nyx-generic-git-update = final.callPackage ../pkgs/nyx-generic-git-update { };

  ai-memory = ai-memory.packages.${system}.default;

  alacritty_git = callOverride ../pkgs/alacritty-git { };

  ananicy-rules-cachyos_git = callOverride ../pkgs/ananicy-cpp-rules { };

  applet-window-title = final.callPackage ../pkgs/applet-window-title { };

  appmenu-gtk3-module = final.callPackage ../pkgs/appmenu-gtk3-module { };

  beautyline-icons = final.callPackage ../pkgs/beautyline-icons { };

  bees_git = callOverride ../pkgs/bees-git { };

  bpftools_full =
    if isLinux then final.callPackage ../pkgs/bpftools-full { } else markBroken final.bpftools;

  busybox_appletless = multiOverride prev.busybox { enableAppletSymlinks = false; } (
    overrideDescription (old: old + " (without applets' symlinks)")
  );

  colmena_git = callOverride ../pkgs/colmena-git { };

  cutty_git = callOverride ../pkgs/cutty-git { };

  distrobox_git = callOverride ../pkgs/distrobox-git { };

  dr460nized-kde-theme = final.callPackage ../pkgs/dr460nized-kde-theme { };

  epic-games-launcher = final.callPackage ../pkgs/epic-games-launcher { };

  evil-helix_git = callOverride ../pkgs/helix-git { evil = true; };

  fetchTorGit = callOverride ../pkgs/fetchtorgit { };

  firedragon-bin-unwrapped = final.callPackage ../pkgs/firedragon-bin { };
  firedragon-bin = wrapFiredragon final.firedragon-bin-unwrapped {
    pname = "firedragon-bin";
    extraPoliciesFiles = [
      "${final.firedragon-bin-unwrapped}/lib/${final.firedragon-bin-unwrapped.libName}/distribution/policies.json"
    ];
  };

  firedragon-catppuccin-bin-unwrapped = final.callPackage ../pkgs/firedragon-bin {
    withCatppuccin = true;
  };
  firedragon-catppuccin-bin = wrapFiredragon final.firedragon-catppuccin-bin-unwrapped {
    pname = "firedragon-catppuccin-bin";
    extraPoliciesFiles = [
      "${final.firedragon-catppuccin-bin-unwrapped}/lib/${final.firedragon-catppuccin-bin-unwrapped.libName}/distribution/policies.json"
    ];
  };

  firefox-unwrapped_nightly = final.callPackage ../pkgs/firefox-nightly { };
  firefox_nightly = wrapFirefoxForBuilder final.firefox-unwrapped_nightly { };

  gamescope_git = callOverride ../pkgs/gamescope-git { };
  gamescope-wsi_git = callOverride ../pkgs/gamescope-git { isWSI = true; };
  gamescope-wsi32_git =
    if has32 then
      callOverride32 ../pkgs/gamescope-git { isWSI = true; }
    else
      markBroken final.gamescope-wsi_git;

  ghostty_git = callOverride ../pkgs/ghostty-git { };

  helix_git = callOverride ../pkgs/helix-git { };

  jscpd = final.callPackage ../pkgs/jscpd {
    jscpdVersion = importJSON ../pkgs/jscpd/manifest.json;
  };

  jujutsu_git = callOverride ../pkgs/jujutsu-git { };

  lan-mouse_git = callOverride ../pkgs/lan-mouse-git { };

  low-latency-layer = final.callPackage ../pkgs/low-latency-layer { };

  libbpf_git = callOverride ../pkgs/libbpf-git { };

  libdrm_git = callOverride ../pkgs/libdrm-git { };
  libdrm32_git = if has32 then callOverride32 ../pkgs/libdrm-git { } else markBroken final.libdrm_git;

  libportal_git = callOverride ../pkgs/libportal-git { };

  linux_cachyos = cachyosPackages.cachyos-lto.kernel;
  linux_cachyos-eac-bin = cachyosBinPackages.kernel;
  linux_cachyos-lto = cachyosPackages.cachyos-lto.kernel;
  linux_cachyos-lto-znver4 = cachyosPackages.cachyos-lto-znver4.kernel;
  linux_cachyos-gcc = cachyosPackages.cachyos-gcc.kernel;
  linux_cachyos-bmq = cachyosPackages.cachyos-bmq.kernel;
  linux_cachyos-bore = cachyosPackages.cachyos-bore.kernel;
  linux_cachyos-eevdf = cachyosPackages.cachyos-eevdf.kernel;
  linux_cachyos-server = cachyosPackages.cachyos-server.kernel;
  linux_cachyos-hardened = cachyosPackages.cachyos-hardened.kernel;
  linux_cachyos-rc = cachyosPackages.cachyos-rc.kernel;
  linux_cachyos-lts = cachyosPackages.cachyos-lts.kernel;
  linux_cachyos-rt-bore = cachyosPackages.cachyos-rt-bore.kernel;
  linux_libre = callOverride ../pkgs/linux-libre { };
  # Falling back to stable must not lose the rc updater, or the next rc would never be picked up.
  linux_libre-rc =
    if isLibreRcLatest then
      libreRcKernel
    else
      final.linux_libre.overrideAttrs (prevAttrs: {
        passthru = prevAttrs.passthru // {
          inherit (libreRcKernel) updateScript;
        };
      });

  linuxPackages_cachyos = cachyosPackages.cachyos-lto;
  linuxPackages_cachyos-eac-bin = cachyosBinPackages;
  linuxPackages_cachyos-lto = cachyosPackages.cachyos-lto;
  linuxPackages_cachyos-lto-znver4 = cachyosPackages.cachyos-lto-znver4;
  linuxPackages_cachyos-gcc = cachyosPackages.cachyos-gcc;
  linuxPackages_cachyos-bmq = cachyosPackages.cachyos-bmq;
  linuxPackages_cachyos-bore = cachyosPackages.cachyos-bore;
  linuxPackages_cachyos-eevdf = cachyosPackages.cachyos-eevdf;
  linuxPackages_cachyos-server = cachyosPackages.cachyos-server;
  linuxPackages_cachyos-hardened = cachyosPackages.cachyos-hardened;
  linuxPackages_cachyos-rc =
    if isCachyosRCLatest then cachyosPackages.cachyos-rc else cachyosPackages.cachyos-lto;
  linuxPackages_cachyos-rt-bore = cachyosPackages.cachyos-rt-bore;
  linuxPackages_cachyos-lts = cachyosPackages.cachyos-lts;
  linuxPackages_libre = final.linuxKernel.packagesFor final.linux_libre // {
    recurseForDerivations = false;
    _description = "Kernel and modules for Linux Libre";
  };
  linuxPackages_libre-rc = final.linuxKernel.packagesFor final.linux_libre-rc // {
    recurseForDerivations = false;
    _description = "Kernel and modules for Linux Libre (RC)";
  };

  luxtorpeda = renamed "luxtorpeda" "luxtorpeda-bin_edge";

  luxtorpeda-bin_edge = final.callPackage ../pkgs/luxtorpeda {
    luxtorpedaVersion = importJSON ../pkgs/luxtorpeda/manifest.json;
  };

  # You should not need "mangohud32_git" since it's embedded in "mangohud_git"
  mangohud_git = callOverride ../pkgs/mangohud-git { };
  mangohud32_git =
    if has32 then callOverride32 ../pkgs/mangohud-git { } else markBroken final.mangohud_git;

  mesa_git = callOverride ../pkgs/mesa-git { };
  mesa32_git = if has32 then callOverride32 ../pkgs/mesa-git { } else markBroken final.mesa_git;

  mokka-kde-theme = final.callPackage ../pkgs/mokka-kde-theme {
    tela-circle-icon-theme = final.tela-circle-icon-theme.overrideAttrs (old: {
      version = "unstable-2026-08-16";
      src = final.fetchFromGitHub {
        owner = "vinceliuice";
        repo = "tela-circle-icon-theme";
        rev = "ee3cf47bcb05c3d99a0860b54254d2ff3d1d2c69";
        hash = "sha256-kvAJH/ptMvSCjk5Equi+8ZzHjSDKQUURUImNDZZXQcs=";
      };
      patches = (old.patches or [ ]) ++ [ ../pkgs/mokka-kde-theme/catppuccin-tela-circle.patch ];
      installPhase = ''
        runHook preInstall
        ./install.sh -d $out/share/icons standard catppuccin
        jdupes --quiet --link-soft --recurse $out/share
        runHook postInstall
      '';
      # Upstream rev ships dangling symlinks
      dontCheckForBrokenSymlinks = true;
    });
  };

  # Pinned to the version on our server
  niks3_nyx = niks3.packages.${system}.niks3;

  nvidia_cachyos = callOverride ../pkgs/nvidia-cachyos { };
  nvidia_cachyos_open = final.nvidia_cachyos.open;
  nvidia_cachyos-gcc = callOverride ../pkgs/nvidia-cachyos {
    linuxPackages_cachyos = final.linuxPackages_cachyos-gcc;
  };
  nvidia_cachyos-gcc_open = final.nvidia_cachyos-gcc.open;
  nvidia_cachyos-lto = callOverride ../pkgs/nvidia-cachyos {
    linuxPackages_cachyos = final.linuxPackages_cachyos-lto;
  };
  nvidia_cachyos-lto_open = final.nvidia_cachyos-lto.open;
  nvidia_cachyos-bmq = callOverride ../pkgs/nvidia-cachyos { variant = "bmq"; };
  nvidia_cachyos-bmq_open = final.nvidia_cachyos-bmq.open;
  nvidia_cachyos-bore = callOverride ../pkgs/nvidia-cachyos { variant = "bore"; };
  nvidia_cachyos-bore_open = final.nvidia_cachyos-bore.open;
  nvidia_cachyos-eevdf = callOverride ../pkgs/nvidia-cachyos { variant = "eevdf"; };
  nvidia_cachyos-eevdf_open = final.nvidia_cachyos-eevdf.open;
  nvidia_cachyos-hardened = callOverride ../pkgs/nvidia-cachyos { variant = "hardened"; };
  nvidia_cachyos-hardened_open = final.nvidia_cachyos-hardened.open;
  nvidia_cachyos-lts = callOverride ../pkgs/nvidia-cachyos { variant = "lts"; };
  nvidia_cachyos-lts_open = final.nvidia_cachyos-lts.open;
  nvidia_cachyos-rc = callOverride ../pkgs/nvidia-cachyos { variant = "rc"; };
  nvidia_cachyos-rc_open = final.nvidia_cachyos-rc.open;
  nvidia_cachyos-rt-bore = callOverride ../pkgs/nvidia-cachyos { variant = "rt-bore"; };
  nvidia_cachyos-rt-bore_open = final.nvidia_cachyos-rt-bore.open;
  nvidia_cachyos-server = callOverride ../pkgs/nvidia-cachyos { variant = "server"; };
  nvidia_cachyos-server_open = final.nvidia_cachyos-server.open;

  mpv-vapoursynth =
    (final.mpv.override {
      mpv-unwrapped = final.mpv-unwrapped.override {
        vapoursynthSupport = true;
        vapoursynth = final.vapoursynth.withPlugins [ final.vapoursynth-mvtools ];
      };
    }).overrideAttrs
      (overrideDescription (old: old + " (includes vapoursynth-mvtools)"));

  niri_git = callOverride ../pkgs/niri-git { };

  nix_git = callOverride ../pkgs/nix-git { };

  nss_git = callOverride ../pkgs/nss-git { };

  openmohaa = final.callPackage ../pkgs/openmohaa {
    openmohaaVersion = importJSON ../pkgs/openmohaa/manifest.json;
  };
  openmohaa_git = callOverride ../pkgs/openmohaa-git { };

  openrgb_git = final.callPackage ../pkgs/openrgb-git { };

  openvr_git = callOverride ../pkgs/openvr-git { };

  pcsx2_git = callOverride ../pkgs/pcsx2-git { };

  pkgsx86_64_v2 = final.pkgsAMD64Microarchs.x86-64-v2;
  pkgsx86_64_v3 = final.pkgsAMD64Microarchs.x86-64-v3;
  pkgsx86_64_v4 = final.pkgsAMD64Microarchs.x86-64-v4;

  pkgsAMD64Microarchs =
    builtins.mapAttrs (arch: _inferiors: makeMicroarchPkgs "x86_64" arch) (
      builtins.removeAttrs final.lib.systems.architectures.inferiors [
        "default"
        "armv5te"
        "armv6"
        "armv7-a"
        "armv8-a"
        "mips32"
        "loongson2f"
      ]
    )
    // {
      recurseForDerivations = false;
      _description = "Nixpkgs + Chaotic-Nyx packages built for many AMD64 microarchitecture.";
    };

  proton-cachyos = renamed "proton-cachyos" "proton-cachyos-bin_edge";

  proton-cachyos-bin_edge = final.callPackage ../pkgs/proton-bin {
    toolTitle = "Proton-CachyOS";
    tarballPrefix = "proton-";
    tarballSuffix = "-x86_64.tar.xz";
    releasePrefix = "cachyos-";
    releaseSuffix = "-slr";
    manifestFilename = "cachyos-manifest.json";
    owner = "CachyOS";
    repo = "proton-cachyos";
  };

  proton-cachyos_x86_64_v3 = renamed "proton-cachyos_x86_64_v3" "proton-cachyos-bin_x86_64_v3";

  proton-cachyos-bin_x86_64_v3 = final.proton-cachyos-bin_edge.override {
    toolTitle = "Proton-CachyOS x86-64-v3";
    toolArch = "x86_64_v3";
    tarballSuffix = "-x86_64_v3.tar.xz";
    manifestFilename = "cachyos-v3-manifest.json";
  };

  proton-ge-custom = renamed "proton-ge-custom" "proton-ge-bin_edge";

  proton-ge-bin_edge = final.callPackage ../pkgs/proton-bin {
    toolTitle = "Proton-GE";
    tarballSuffix = "-x86_64.tar.gz";
    releasePrefix = "GE-Proton";
    releaseSuffix = "";
    manifestFilename = "ge-manifest.json";
    owner = "GloriousEggroll";
    repo = "proton-ge-custom";
  };

  pwvucontrol_git = callOverride ../pkgs/pwvucontrol-git { };

  qhostty_git = callOverride ../pkgs/qhostty-git { };

  qtile_git = with final; python311Packages.toPythonApplication qtile-module_git;
  qtile-module_git = callOverride ../pkgs/qtile-git { };
  qtile-extras_git = callOverride ../pkgs/qtile-extras-git { };

  inherit (recomplauncher.packages.x86_64-linux) recomplauncher recomplauncher-unwrapped;

  river_git = callOverride ../pkgs/river-git { };

  rustc_nightly = rust-overlay.packages.${system}.rust-nightly;

  sdl_git = callOverride ../pkgs/sdl-git { };

  shadps4_git = callOverride ../pkgs/shadps4-git { };

  spirv-headers_git = callOverride ../pkgs/spirv-headers-git { };

  sway-unwrapped_git = callOverride ../pkgs/sway-unwrapped-git { };
  sway_git = prev.sway.override {
    sway-unwrapped = final.sway-unwrapped_git;
  };

  swaylock-plugin_git = callOverride ../pkgs/swaylock-plugin-git { };

  systemd-boot-cachyos-signed = cachyosBinPackages.signedBootloader;
  systemd_cachyos-eac = cachyosBinPackages.systemdWithSignedBootloader;

  tde2e_git = callOverride ../pkgs/tdlib-git/tde2e.nix { };
  tdlib_git = callOverride ../pkgs/tdlib-git { };
  telegram-desktop-unwrapped_git = callOverride ../pkgs/telegram-desktop-git { };
  telegram-desktop_git = final.telegram-desktop.override {
    unwrapped = final.telegram-desktop-unwrapped_git;
  };
  tg-owt_git = callOverride ../pkgs/tg-owt-git { };
  tlottie_git = final.callPackage ../pkgs/tlottie-git { };
  wallet-engine-bindgen_git = final.callPackage ../pkgs/wallet-engine-bindgen-git { };
  wallet-engine_git = final.callPackage ../pkgs/wallet-engine-git { };

  vulkanPackages_latest = callOverride ../pkgs/vulkan-versioned {
    vulkanVersions = importJSON ../pkgs/vulkan-versioned/manifest-latest.json;
  };

  xdg-desktop-portal-wlr_git = callOverride ../pkgs/portal-wlr-git { };

  wayland_git = callOverride ../pkgs/wayland-git { };
  wayland-protocols_git = callOverride ../pkgs/wayland-protocols-git { };
  wayland-scanner_git = prev.wayland-scanner.overrideAttrs (_: {
    inherit (final.wayland_git) src;
  });

  wlroots_git = callOverride ../pkgs/wlroots-git { };

  yt-dlp_git = callOverride ../pkgs/yt-dlp-git { };

  zed-editor_git = callOverride ../pkgs/zed-editor-git { };
  zed-editor-fhs_git = final.zed-editor_git.fhs;

  zfs_cachyos = cachyosDrvDropUpdateScript cachyosPackages.zfs;
}
