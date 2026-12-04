{
  final,
  ...
}@inputs:

let
  inherit (final.stdenv.hostPlatform) isx86_64 isLinux;
  inherit (final.lib.trivial) importJSON;

  # CachyOS repeating stuff.
  mainVersions = importJSON ./manifest.json;
  bmqVars = importJSON ./config-vars/cachyos-bmq.json;
  bmqVersions = importJSON ./manifest-bmq.json;
  boreVars = importJSON ./config-vars/cachyos-bore.json;
  boreVersions = importJSON ./manifest-bore.json;
  eevdfVars = importJSON ./config-vars/cachyos-eevdf.json;
  eevdfVersions = importJSON ./manifest-eevdf.json;
  hardenedVars = importJSON ./config-vars/cachyos-hardened.json;
  hardenedVersions = importJSON ./manifest-hardened.json;
  ltoVars = importJSON ./config-vars/cachyos-lto.json;
  ltsVars = importJSON ./config-vars/cachyos-lts.json;
  ltsVersions = importJSON ./manifest-lts.json;
  rcVars = importJSON ./config-vars/cachyos-rc.json;
  rcVersions = importJSON ./manifest-rc.json;
  rtBoreVars = importJSON ./config-vars/cachyos-rt-bore.json;
  rtBoreVersions = importJSON ./manifest-rt-bore.json;
  serverVars = importJSON ./config-vars/cachyos-server.json;
  serverVersions = importJSON ./manifest-server.json;

  # Clang/LTO things
  pkgsLLVM = import ./lib/llvm-pkgs.nix inputs;

  ltoKernelAttrs = {
    taste = "linux-cachyos";
    configPath = ./config-nix/cachyos-lto.x86_64-linux.nix;
    cachyVars = ltoVars;

    inherit (pkgsLLVM) callPackage;
    stdenv = pkgsLLVM.clangStdenv;

    zfsOverride = {
      inherit (final)
        autoreconfHook269
        util-linux
        coreutils
        perl
        udevCheckHook
        zlib
        libuuid
        python3
        attr
        openssl
        libtirpc
        nfs-utils
        gawk
        gnugrep
        gnused
        systemd
        systemdMinimal
        smartmontools
        sysstat
        pkg-config
        curl
        pam
        nix-update-script
        ;
    };

    description = "Linux EEVDF + Clang ThinLTO Cachy Sauce Kernel by CachyOS with other patches and improvements";
  };

  isUnsupported = !isx86_64 || !isLinux;

  mkCachyKernel =
    if isUnsupported then
      _attrs: {
        kernel = throw "Cachyos kernels are not supported on this system";
        recurseForDerivations = false;
      }
    else
      {
        callPackage ? final.callPackage,
        ...
      }@attrs:
      callPackage ./packages-for.nix (
        {
          versions = mainVersions;
          inherit inputs;
          cachyOverride = newAttrs: mkCachyKernel (attrs // newAttrs);
        }
        // attrs
      );

  gccKernel = mkCachyKernel {
    taste = "linux-cachyos";
    configPath = ./config-nix/cachyos-gcc.x86_64-linux.nix;

    cachyVars = ltoVars // {
      "_use_llvm_lto" = "none";
    };

    description = "Linux EEVDF Cachy Sauce Kernel by CachyOS with other patches and improvements";

    # since all flavors use the same manifest.json, we just need the updateScript in one of them
    withUpdateScript = "stable";
  };

  preventBuildingKernelModules =
    _kernel: _final: prev:
    prev // { recurseForDerivations = false; };
in
{
  inherit
    mainVersions
    rcVersions
    hardenedVersions
    mkCachyKernel
    ;

  cachyos-gcc = gccKernel;

  cachyos-lts = mkCachyKernel {
    taste = "linux-cachyos-lts";
    configPath = ./config-nix/cachyos-lts.x86_64-linux.nix;
    cachyVars = ltsVars;

    versions = ltsVersions;
    withUpdateScript = "lts";

    description = "Linux EEVDF + Cachy Sauce Kernel by CachyOS with other patches and improvements - Long Term Service";

    packagesExtend = preventBuildingKernelModules;
  };

  cachyos-bmq = mkCachyKernel {
    taste = "linux-cachyos-bmq";
    configPath = ./config-nix/cachyos-bmq.x86_64-linux.nix;
    cachyVars = bmqVars;

    versions = bmqVersions;
    withUpdateScript = "bmq";

    description = "Linux BMQ + Cachy Sauce scheduler Kernel by CachyOS with other patches and improvements";

    packagesExtend = preventBuildingKernelModules;
  };

  cachyos-bore = mkCachyKernel {
    taste = "linux-cachyos-bore";
    configPath = ./config-nix/cachyos-bore.x86_64-linux.nix;
    cachyVars = boreVars;

    versions = boreVersions;
    withUpdateScript = "bore";

    description = "Linux BORE + Cachy Sauce scheduler Kernel by CachyOS with other patches and improvements";

    packagesExtend = preventBuildingKernelModules;
  };

  cachyos-eevdf = mkCachyKernel {
    taste = "linux-cachyos-eevdf";
    configPath = ./config-nix/cachyos-eevdf.x86_64-linux.nix;
    cachyVars = eevdfVars;

    versions = eevdfVersions;
    withUpdateScript = "eevdf";

    description = "Linux EEVDF scheduler + Cachy Sauce Kernel by CachyOS with other patches and improvements";

    packagesExtend = preventBuildingKernelModules;
  };

  cachyos-rc = mkCachyKernel (
    ltoKernelAttrs
    // {
      taste = "linux-cachyos-rc";
      configPath = ./config-nix/cachyos-rc.x86_64-linux.nix;
      cachyVars = rcVars;

      versions = rcVersions;
      withUpdateScript = "rc";

      description = "Linux Clang ThinLTO + Cachy Sauce Kernel by CachyOS with other patches and improvements - Release Candidate";

      packagesExtend = preventBuildingKernelModules;
    }
  );

  cachyos-lto = mkCachyKernel ltoKernelAttrs;

  cachyos-lto-znver4 = mkCachyKernel (
    ltoKernelAttrs
    // {
      configPath = ./config-nix/cachyos-znver4.x86_64-linux.nix;
      cachyVars = ltoVars // {
        _processor_opt = "ZEN4";
      };

      packagesExtend = preventBuildingKernelModules;
    }
  );

  cachyos-rt-bore = mkCachyKernel {
    taste = "linux-cachyos-rt-bore";
    configPath = ./config-nix/cachyos-rt-bore.x86_64-linux.nix;
    cachyVars = rtBoreVars;

    versions = rtBoreVersions;
    withUpdateScript = "rt-bore";

    description = "Linux BORE-RT + Cachy Sauce Kernel by CachyOS with other patches and improvements";

    packagesExtend = preventBuildingKernelModules;
  };

  cachyos-server = mkCachyKernel {
    taste = "linux-cachyos-server";
    configPath = ./config-nix/cachyos-server.x86_64-linux.nix;
    cachyVars = serverVars;

    versions = serverVersions;
    withUpdateScript = "server";

    description = "Linux EEVDF scheduler Kernel by CachyOS targeted for Servers";

    packagesExtend = preventBuildingKernelModules;
  };

  cachyos-hardened = mkCachyKernel {
    taste = "linux-cachyos-hardened";
    configPath = ./config-nix/cachyos-hardened.x86_64-linux.nix;
    cachyVars = hardenedVars;

    versions = hardenedVersions;
    withUpdateScript = "hardened";

    description = "Linux BORE scheduler and hardened Kernel by CachyOS with other patches and improvements";

    packagesExtend = preventBuildingKernelModules;
  };

  zfs =
    if isUnsupported then
      throw "Cachyos ZFS is not supported on this system"
    else
      final.zfs_2_4.overrideAttrs (
        finalAttrs: prevAttrs: {
          inherit (gccKernel.zfs_cachyos) src version;
          name = "zfs-user-${finalAttrs.version}";
          patches = [ ];
          passthru = prevAttrs.passthru // {
            kernelModuleAttribute = "zfs_cachyos";
          };
          postPatch = builtins.replaceStrings [ "grep --quiet '^Linux-M" ] [ "# " ] prevAttrs.postPatch;
        }
      );
}
