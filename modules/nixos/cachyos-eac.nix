{
  config,
  lib,
  pkgs,
  ...
}:
{
  options.chaotic.cachyos-eac.enable = lib.mkEnableOption ''
    the CachyOS-signed systemd-boot loader and EAC kernel specialisation on x86_64 UEFI systems
  '';

  config = lib.mkIf config.chaotic.cachyos-eac.enable {
    boot.loader.systemd-boot.enable = true;
    systemd.package = pkgs.systemd_cachyos-eac;

    specialisation.eac.configuration =
      { config, ... }:
      let
        kernelConfig = config.boot.kernelPackages.kernel.config;
        missingOptions = builtins.filter (option: !kernelConfig.isYes option) [
          "EFI_STUB"
          "MODULES"
          "MODULE_SIG"
          "KEXEC_CORE"
          "SECURITYFS"
          "SECURITY_LOCKDOWN_LSM"
          "SECURITY_LANDLOCK"
          "SECURITY_YAMA"
          "INTEGRITY"
          "BPF_LSM"
        ];
      in
      {
        boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_cachyos-eac-bin;
        boot.kernelParams = lib.mkAfter [
          "lockdown=integrity"
          "module.sig_enforce=1"
          "intel_iommu=on"
          "iommu.passthrough=0"
          "sysctl.kernel.kexec_load_disabled=1"
        ];
        security.lsm = lib.mkForce [
          "landlock"
          "lockdown"
          "yama"
          "integrity"
          "bpf"
        ];

        assertions = [
          {
            assertion = missingOptions == [ ];
            message = "The EAC specialisation kernel must enable ${
              lib.concatMapStringsSep ", " (option: "CONFIG_${option}") missingOptions
            }.";
          }
          {
            assertion = kernelConfig.isYes "INTEL_IOMMU" || kernelConfig.isYes "AMD_IOMMU";
            message = "The EAC specialisation kernel must enable CONFIG_INTEL_IOMMU or CONFIG_AMD_IOMMU.";
          }
          {
            assertion = kernelConfig.isEnabled "TCG_TPM";
            message = "The EAC specialisation kernel must enable CONFIG_TCG_TPM.";
          }
        ];
      };
  };
}
