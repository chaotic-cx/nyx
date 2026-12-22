# Loaded with callOverride instead of callPackage, which would replace the kernel's own
# `override` (NixOS calls it with `features`) by one that re-enters this file.
{
  final,
  channel ? "stable",
  ...
}:
let
  inherit (final)
    lib
    fetchurl
    linux_latest
    linux_testing
    callPackage
    ;

  channels = {
    stable = {
      attrName = "linux_libre";
      manifestFile = "manifest.json";
      baseKernel = linux_latest;
      # Release directories like 7.3.10-gnu
      tagPattern = "[0-9]+(\\.[0-9]+)+-gnu[0-9]*";
    };
    rc = {
      attrName = "linux_libre-rc";
      manifestFile = "manifest-rc.json";
      baseKernel = linux_testing;
      # Release directories like 7.4-rc7-gnu
      tagPattern = "[0-9]+(\\.[0-9]+)+-rc[0-9]+-gnu[0-9]*";
    };
  };

  inherit (channels.${channel} or (throw "Unsupported linux-libre channel: ${channel}"))
    attrName
    manifestFile
    baseKernel
    tagPattern
    ;

  manifest = lib.importJSON ./${manifestFile};
in
# Nixpkgs dropped its own linux_libre in 2025-10 ("lack of maintenance"), but the
# generic kernel build and its config still work with FSFLA's already-deblobbed tarball.
(baseKernel.override {
  argsOverride = {
    inherit (manifest) version;
    modDirVersion = "${lib.versions.pad 3 manifest.version}-gnu";
    src = fetchurl {
      url = "https://linux-libre.fsfla.org/pub/linux-libre/releases/${manifest.tag}/linux-libre-${manifest.tag}.tar.xz";
      inherit (manifest) hash;
    };
    isLibre = true;
  };
}).overrideAttrs
  (prevAttrs: {
    passthru = prevAttrs.passthru // {
      updateScript = callPackage ./update.nix { inherit attrName manifestFile tagPattern; };
    };
  })
