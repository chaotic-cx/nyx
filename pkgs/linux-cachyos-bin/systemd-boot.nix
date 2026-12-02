{
  lib,
  runCommand,
  sbsigntool,
  systemd,
  zstd,
  eacCertificate,
  platforms,
  src,
  version,
}:
let
  efiPath = "lib/systemd/boot/efi/systemd-bootx64.efi";
  signedBootloader =
    runCommand "systemd-boot-cachyos-signed-${version}"
      {
        nativeBuildInputs = [
          sbsigntool
          zstd
        ];
        passthru.certificate = eacCertificate;
        meta = {
          description = "CachyOS-signed systemd-boot EFI executable";
          license = lib.licenses.lgpl21Plus;
          inherit platforms;
        };
      }
      ''
        mkdir -p "$out"
        tar --zstd -xOf ${src} usr/${efiPath}.signed > "$out/systemd-bootx64.efi.signed"
        sbverify --cert ${eacCertificate} "$out/systemd-bootx64.efi.signed"
      '';
  systemdWithSignedBootloader = systemd.overrideAttrs (old: {
    postFixup = (old.postFixup or "") + ''
      install -m644 ${signedBootloader}/systemd-bootx64.efi.signed "$out/${efiPath}.signed"
    '';
    meta = old.meta // {
      inherit platforms;
    };
  });
in
{
  inherit signedBootloader systemdWithSignedBootloader;
}
