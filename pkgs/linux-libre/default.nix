{
  lib,
  fetchurl,
  linux_latest,
  callPackage,
}:
let
  manifest = lib.importJSON ./manifest.json;
in
# Nixpkgs dropped its own linux_libre in 2025-10 ("lack of maintenance"), but the
# generic kernel build and its config still work with FSFLA's already-deblobbed tarball.
(linux_latest.override {
  argsOverride = {
    inherit (manifest) version;
    modDirVersion = manifest.tag;
    src = fetchurl {
      url = "https://linux-libre.fsfla.org/pub/linux-libre/releases/${manifest.tag}/linux-libre-${manifest.tag}.tar.xz";
      inherit (manifest) hash;
    };
    isLibre = true;
  };
}).overrideAttrs
  (prevAttrs: {
    passthru = prevAttrs.passthru // {
      updateScript = callPackage ./update.nix { };
    };
  })
