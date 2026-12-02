{
  lib,
  stdenv,
  stdenvNoCC,
  fetchurl,
  linuxManualConfig,
  llvmPackages_23,
  autoPatchelfHook,
  binutils-unwrapped,
  elfutils,
  gcc,
  pkg-config,
  xxhash,
  zlib,
  zstd,
  sbsigntool,
  callPackage,
  manifest,
  sources,
  moduleTree,
  unpack,
  eacCertificate,
  platforms,
  repo,
}:
let
  inherit (manifest) modDirVersion version;
  configfile =
    assert lib.assertMsg (
      builtins.hashFile "sha256" ./config == manifest.configHash
    ) "CachyOS EAC config differs from the manifest. Run the package updater.";
    ./config;
  inherit (manifest.source) tag;
  kernelSource = fetchurl {
    url = "https://github.com/CachyOS/linux/releases/download/${tag}/${tag}.tar.gz";
    sha256 = manifest.source.hash;
  };

  # The shipped objtool requires x86-64-v4 even on the baseline repository.
  # Compile only this host tool for the Nix build machine.
  objtool = stdenv.mkDerivation {
    pname = "cachyos-eac-objtool";
    inherit version;
    src = kernelSource;
    nativeBuildInputs = [ pkg-config ];
    buildInputs = [
      binutils-unwrapped
      elfutils
      xxhash
    ];
    enableParallelBuilding = true;
    makeFlags = [
      "-C"
      "tools/objtool"
    ];
    installPhase = ''
      runHook preInstall
      install -Dm755 tools/objtool/objtool "$out/bin/objtool"
      runHook postInstall
    '';
  };

  # Use the same config predicates and module build hooks as Nixpkgs.
  kernelMetadata = linuxManualConfig {
    inherit version modDirVersion configfile;
    inherit (llvmPackages_23) stdenv;
    src = kernelSource;
    allowImportFromDerivation = false;
    extraMakeFlags = [
      "LLVM=1"
      "LD=${lib.getExe' llvmPackages_23.lld "ld.lld"}"
    ];
  };

  headers = stdenvNoCC.mkDerivation {
    pname = "linux-cachyos-eac-bin-headers";
    inherit version;
    src = sources.headers;
    nativeBuildInputs = [
      autoPatchelfHook
      zstd
    ];
    buildInputs = [
      elfutils
      gcc.cc.lib
      xxhash
      zlib
      zstd
    ];
    dontStrip = true;
    dontBuild = true;
    unpackPhase = unpack;
    installPhase = ''
      runHook preInstall
      cmp ${configfile} ${moduleTree}/build/.config
      test "$(cat ${moduleTree}/build/include/config/kernel.release)" = ${modDirVersion}
      mkdir -p "$out/lib/modules/${modDirVersion}"
      mv ${moduleTree}/build "$out/lib/modules/${modDirVersion}/build"
      ln -s "lib/modules/${modDirVersion}/build/vmlinux" "$out/vmlinux"
      ln -sfn ${objtool}/bin/objtool "$out/lib/modules/${modDirVersion}/build/tools/objtool/objtool"
      # Nixpkgs supplies kmodigest for local builds. The upstream helper needs
      # Arch's OpenSSL ABI and the CachyOS private key to sign modules.
      rm "$out/lib/modules/${modDirVersion}/build/scripts/sign-file"
      runHook postInstall
    '';
    meta = { inherit platforms; };
  };

  kernel = lib.makeOverridable (
    {
      features ? { },
      kernelPatches ? [ ],
      randstructSeed ? "",
    }:
    assert lib.assertMsg (
      kernelPatches == [ ]
    ) "The binary CachyOS EAC kernel cannot apply kernel patches.";
    assert lib.assertMsg (
      randstructSeed == ""
    ) "The binary CachyOS EAC kernel cannot change its randstruct seed.";
    stdenvNoCC.mkDerivation {
      pname = "linux-cachyos-eac-bin";
      inherit version;
      src = sources.kernel;
      nativeBuildInputs = [
        sbsigntool
        zstd
      ];
      dontBuild = true;
      dontFixup = true;
      unpackPhase = unpack;
      installPhase = ''
        runHook preInstall
        sbverify --cert ${eacCertificate} ${moduleTree}/vmlinuz
        mkdir -p "$out/lib/modules"
        mv ${moduleTree}/vmlinuz "$out/bzImage"
        # aggregateModules expects Nixpkgs' kmodigest metadata. CachyOS
        # modules already carry their own signatures.
        touch ${moduleTree}/modules.cer
        mv ${moduleTree} "$out/lib/modules/"
        runHook postInstall
      '';
      passthru = {
        inherit (kernelMetadata)
          baseVersion
          buildDTBs
          commonMakeFlags
          config
          configfile
          installTargetFor
          kernelAtLeast
          kernelOlder
          moduleBuildDependencies
          stdenv
          target
          withRust
          ;
        src = kernelSource;
        inherit kernelPatches modDirVersion;
        dev = headers;
        isLTS = false;
        isZen = true;
        features = {
          efiBootStub = kernelMetadata.config.isYes "EFI_STUB";
          ia32Emulation = kernelMetadata.config.isYes "IA32_EMULATION";
          netfilterRPFilter = kernelMetadata.config.isEnabled "IP_NF_MATCH_RPFILTER";
        }
        // features;
        updateScript = callPackage ./update.nix { inherit repo; };
        enroll = callPackage ./enroll.nix { inherit eacCertificate; };
      };
      meta = {
        description = "CachyOS-signed Linux kernel for Easy Anti-Cheat Linux v2";
        homepage = "https://github.com/CachyOS/linux-cachyos";
        license = lib.licenses.gpl2Only;
        inherit platforms;
      };
    }
  ) { };

in
{
  inherit kernel;
}
