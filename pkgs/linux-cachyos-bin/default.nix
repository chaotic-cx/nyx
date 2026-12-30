{
  lib,
  stdenvNoCC,
  cacert,
  curl,
  runCommand,
  linuxPackages,
  nvidia_cachyos,
  zfs_cachyos,
  zstd,
  kmod,
  callPackage,
}:
let
  manifest = lib.importJSON ./manifest.json;
  inherit (manifest) pkgVersion modDirVersion;

  # Nixpkgs' legacy_580 lags CachyOS's signed module; NVIDIA requires exact version parity.
  nixpkgsLegacy580 = linuxPackages.nvidiaPackages.legacy_580;
  legacy580Userspace = linuxPackages.nvidiaPackages.mkDriver {
    inherit (nixpkgsLegacy580)
      settingsVersion
      persistencedVersion
      ;
    version = manifest.nvidia580Version;
    sha256_64bit = manifest.nvidia580UserspaceHash;
    settingsSha256 = nixpkgsLegacy580.settings.src.outputHash;
    persistencedSha256 = nixpkgsLegacy580.persistenced.src.outputHash;
  };

  archive = "https://archive.cachyos.org/archive/cachyos";
  repo = "https://mirror.cachyos.org/repo/x86_64/cachyos";
  # Both hosts answer missing files with HTTP 200 and an HTML notice. fetchurl
  # accepts that response and fails on the hash check instead of trying the
  # next URL, so validate the zstd frame before accepting the download.
  fetchPackage =
    pin:
    stdenvNoCC.mkDerivation {
      name = pin.file;
      outputHash = pin.hash;
      outputHashMode = "flat";
      nativeBuildInputs = [
        cacert
        curl
        zstd
      ];
      buildCommand = ''
        for url in ${
          lib.escapeShellArgs [
            "${archive}/${pin.file}"
            "${repo}/${pin.file}"
          ]
        }; do
          if curl -fsSL "$url" -o "$out" && zstd --test --quiet "$out"; then
            exit 0
          fi
        done
        echo "Could not fetch ${pin.file} from ${archive} or ${repo}" >&2
        exit 1
      '';
    };
  sources = lib.mapAttrs (_packageName: fetchPackage) manifest.packages;

  platforms = [ "x86_64-linux" ];

  eacCertificate = runCommand "cachyos-eac-ca.crt" { nativeBuildInputs = [ zstd ]; } ''
    tar --zstd -xOf ${sources.certificate} usr/share/cachyos-eac/cachyos-eac-ca.crt > "$out"
  '';

  inherit
    (callPackage ./systemd-boot.nix {
      inherit eacCertificate platforms;
      src = sources.bootloader;
      inherit (manifest.packages.bootloader) version;
    })
    signedBootloader
    systemdWithSignedBootloader
    ;

  moduleTree = "usr/lib/modules/${modDirVersion}";
  unpack = ''
    tar --zstd -xf "$src"
    grep -Fx 'pkgver = ${pkgVersion}' .PKGINFO
    test -d ${moduleTree}
    test "$(printf '%s\n' usr/lib/modules/*)" = ${moduleTree}
  '';

  inherit
    (callPackage ./kernel.nix {
      inherit
        eacCertificate
        manifest
        moduleTree
        platforms
        repo
        sources
        unpack
        ;
    })
    kernel
    ;

  modulePackage =
    name: moduleVersion: license:
    stdenvNoCC.mkDerivation {
      pname = "linux-cachyos-eac-bin-${name}";
      version = moduleVersion;
      src = sources.${name};
      nativeBuildInputs = [
        kmod
        zstd
      ];
      dontBuild = true;
      dontFixup = true;
      unpackPhase = unpack;
      installPhase = ''
        runHook preInstall
        for module in ${moduleTree}/extramodules/*.ko.zst; do
          zstd -dc "$module" > check.ko
          read -r release _ < <(modinfo -F vermagic check.ko)
          test "$release" = ${modDirVersion}
          test "$(tail -c 28 check.ko)" = '~Module signature appended~'
          touch "''${module%.zst}.cer"
        done
        mkdir -p "$out/lib/modules/${modDirVersion}"
        mv ${moduleTree}/extramodules "$out/lib/modules/${modDirVersion}/"
        runHook postInstall
      '';
      meta = { inherit license platforms; };
    };

  nvidiaPackages =
    let
      matchVersion =
        source: expected: package:
        assert lib.assertMsg (
          package.version == expected
        ) "CachyOS EAC needs NVIDIA userspace ${expected}, but ${source} provides ${package.version}.";
        package;
      production =
        (matchVersion "Chaotic Nyx's nvidia_cachyos" manifest.nvidiaOpenVersion nvidia_cachyos)
        .overrideAttrs
          (old: {
            passthru = old.passthru // {
              mod = throw "The CachyOS EAC production driver requires hardware.nvidia.open = true.";
              open = modulePackage "nvidia-open" manifest.nvidiaOpenVersion lib.licenses.mit;
            };
          });
      legacy_580 = legacy580Userspace.overrideAttrs (old: {
        passthru = old.passthru // {
          mod = modulePackage "nvidia-580xx" manifest.nvidia580Version lib.licenses.unfree;
          open = null;
        };
      });
    in
    {
      inherit production legacy_580;
      stable = production;
    };

  zfsUserspace =
    assert lib.assertMsg (zfs_cachyos.version == manifest.zfsVersion)
      "CachyOS EAC needs ZFS userspace ${manifest.zfsVersion}, but Nyx provides ${zfs_cachyos.version}.";
    zfs_cachyos;

  zfsModule = modulePackage "zfs" manifest.zfsVersion lib.licenses.cddl;
in
lib.makeExtensible (self: {
  inherit kernel nvidiaPackages;
  inherit signedBootloader systemdWithSignedBootloader;
  inherit (self.kernel) kernelAtLeast kernelOlder stdenv;
  inherit (linuxPackages) cpupower;
  nvidia_x11 = nvidiaPackages.stable;
  r8125 = modulePackage "r8125" pkgVersion lib.licenses.gpl2Only;
  zfs_cachyos = zfsModule;
  zfs_2_4 = zfsModule;
  inherit zfsUserspace;
})
