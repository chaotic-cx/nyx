{
  lib,
  stdenvNoCC,
  fetchurl,
  runCommand,
  linuxPackages,
  zfs_cachyos,
  zstd,
  kmod,
  callPackage,
}:
let
  manifest = lib.importJSON ./manifest.json;
  inherit (manifest) pkgVersion modDirVersion;
  repo = "https://mirror.cachyos.org/repo/x86_64/cachyos";
  # The archive keeps every release immutable; the mirror only holds the
  # current one and answers HTTP 200 with an HTML notice for pruned packages,
  # which fetchurl reports as a hash mismatch instead of trying the next URL.
  # The archive does not carry the release-independent packages, so they still
  # come from the mirror.
  sources = lib.mapAttrs (
    _packageName: pin:
    fetchurl {
      urls = [
        "https://archive.cachyos.org/archive/cachyos/${pin.file}"
        "${repo}/${pin.file}"
      ];
      sha256 = pin.hash;
    }
  ) manifest.packages;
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
        expected: package:
        assert lib.assertMsg (
          package.version == expected
        ) "CachyOS EAC needs NVIDIA userspace ${expected}, but Nixpkgs provides ${package.version}.";
        package;
      production =
        (matchVersion manifest.nvidiaOpenVersion linuxPackages.nvidiaPackages.production).overrideAttrs
          (old: {
            passthru = old.passthru // {
              mod = throw "The CachyOS EAC production driver requires hardware.nvidia.open = true.";
              open = modulePackage "nvidia-open" manifest.nvidiaOpenVersion lib.licenses.mit;
            };
          });
      legacy_580 =
        (matchVersion manifest.nvidia580Version linuxPackages.nvidiaPackages.legacy_580).overrideAttrs
          (old: {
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
  nvidia_x11 = nvidiaPackages.stable;
  r8125 = modulePackage "r8125" pkgVersion lib.licenses.gpl2Only;
  zfs_cachyos = zfsModule;
  zfs_2_4 = zfsModule;
  inherit zfsUserspace;
})
