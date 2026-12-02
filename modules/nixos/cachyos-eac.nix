{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.chaotic.cachyos-eac;
in
{
  options.chaotic.cachyos-eac = {
    enable = lib.mkEnableOption ''
      the CachyOS-signed systemd-boot loader and EAC kernel specialisation on x86_64 UEFI systems
    '';
    service.enable = lib.mkEnableOption "the Easy Anti-Cheat v2 service in the EAC specialisation" // {
      default = cfg.enable;
      defaultText = lib.literalExpression "config.chaotic.cachyos-eac.enable";
    };
  };

  config = lib.mkMerge [
    (lib.mkIf cfg.enable {
      boot.loader.systemd-boot.enable = true;
      systemd.package = pkgs.systemd_cachyos-eac;

      specialisation.eac.configuration =
        { config, pkgs, ... }:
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
    })

    (lib.mkIf cfg.service.enable {
      # Adapted from https://tangled.org/neoney.tngl.sh/nixus/tree/2c3a5ed12a8eb21384b21ae9feba21d9737a67e1
      specialisation.eac.configuration =
        { pkgs, ... }:
        let
          serviceName = "easyanticheat_eos";
          serviceBinary = "/usr/local/bin/${serviceName}";
          serviceLibraries = [
            pkgs.systemd
            pkgs.stdenv.cc.cc.lib
          ];
        in
        {
          security.polkit = {
            enable = true;
            enablePkexecWrapper = true;
          };

          programs.nix-ld = {
            enable = true;
            libraries = serviceLibraries;
          };

          # The installer writes its binary and vendor units to these directories.
          systemd.tmpfiles.rules = [
            "d /usr/local/bin 0755 root root -"
            "d /usr/lib/systemd/system/sockets.target.d 0755 root root -"
          ];

          systemd.sockets.${serviceName} = {
            wantedBy = [ "sockets.target" ];
            socketConfig.ListenSequentialPacket = "@${serviceName}";
          };

          systemd.services.${serviceName} = {
            description = "Easy Anti-Cheat (Epic Online Services)";
            requires = [ "${serviceName}.socket" ];
            startLimitIntervalSec = 10;
            startLimitBurst = 20;
            unitConfig.ConditionPathExists = serviceBinary;
            environment = {
              EAC_MODE_SERVICE = "1";
              NIX_LD = pkgs.stdenv.cc.bintools.dynamicLinker;
              NIX_LD_LIBRARY_PATH = lib.makeLibraryPath serviceLibraries;
            };
            serviceConfig = {
              ExecStart = serviceBinary;
              Type = "notify";
              NonBlocking = true;
              TimeoutStartSec = 10;
            };
          };
        };
    })
  ];
}
