# nix run .#checks.x86_64-linux.cachyos-eac-bin.driverInteractive
{
  nixpkgs,
  chaotic,
  system,
}:
let
  pkgs = import nixpkgs {
    inherit system;
    config.allowUnfree = true;
    overlays = [ chaotic.overlays.default ];
  };
  kernelPackages = pkgs.linuxPackages_cachyos-eac-bin;
  inherit (kernelPackages) kernel nvidiaPackages;
  nvidiaModules =
    branch: open:
    (nixpkgs.lib.nixosSystem {
      inherit system;
      modules = [
        {
          nixpkgs.pkgs = pkgs;
          boot.kernelPackages = kernelPackages;
          services.xserver.videoDrivers = [ "nvidia" ];
          hardware.nvidia = { inherit branch open; };
        }
      ];
    }).config.boot.extraModulePackages;
  localModule = (pkgs.linuxPackagesFor kernel).v4l2loopback;
  eacLsms = [
    "landlock"
    "lockdown"
    "yama"
    "integrity"
    "bpf"
  ];
  eacKernelParams = [
    "lockdown=integrity"
    "module.sig_enforce=1"
    "intel_iommu=on"
    "iommu.passthrough=0"
    "sysctl.kernel.kexec_load_disabled=1"
  ];
  expectedKernelParams = eacKernelParams ++ [ "lsm=${pkgs.lib.concatStringsSep "," eacLsms}" ];
  eacTestAddons =
    { config, ... }:
    {
      boot.extraModulePackages = [ config.boot.kernelPackages.r8125 ];
      boot.supportedFilesystems.zfs = true;
      boot.zfs.package = config.boot.kernelPackages.zfsUserspace;
      networking.hostId = "318e2410";
    };
  eacKernelConfig =
    {
      config,
      lib,
      pkgs,
      ...
    }:
    {
      boot.kernelPackages = pkgs.linuxPackages_cachyos-eac-bin;
      boot.kernelParams = eacKernelParams;
      security.lsm = lib.mkForce eacLsms;

      assertions = [
        {
          assertion = config.boot.kernelPackages.kernel.config.isYes "MODULE_SIG_FORCE";
          message = "The upstream EAC kernel must require signed modules.";
        }
      ];
    };
  vmConfig = {
    virtualisation.memorySize = 2048;
    virtualisation.emptyDiskImages = [ 1024 ];
    virtualisation.qemu.options = [
      "-machine q35,accel=kvm,kernel-irqchip=split"
      "-device intel-iommu,intremap=on,device-iotlb=on"
    ];
  };
  checkEacRuntime = ''
    machine.succeed("test \"$(uname -r)\" = ${kernel.modDirVersion}")
    cmdline = machine.succeed("cat /proc/cmdline").split()
    for expected in ${builtins.toJSON expectedKernelParams}:
        key = expected.split("=", 1)[0]
        actual = [arg for arg in cmdline if arg.startswith(key + "=")]
        assert actual == [expected], f"Expected {expected} on the kernel command line, got {actual}"

    machine.succeed("grep -F '[integrity]' /sys/kernel/security/lockdown")
    machine.succeed("test \"$(cat /sys/module/module/parameters/sig_enforce)\" = Y")
    machine.succeed("tr ',' '\\n' < /sys/kernel/security/lsm | grep -Fx bpf")
    machine.succeed("test \"$(cat /proc/sys/kernel/kexec_load_disabled)\" = 1")
    machine.succeed("device=$(readlink -f /sys/class/block/vdb/device); grep -Ex 'DMA(-FQ)?' \"$device/../iommu_group/type\"")
    machine.succeed("modprobe r8125 && test -d /sys/module/r8125")
    machine.succeed("modprobe zfs && test -d /sys/module/zfs")
  '';
in
{
  cachyos-eac-bin-packages =
    assert builtins.elem nvidiaPackages.production.open (nvidiaModules "stable" true);
    assert builtins.elem nvidiaPackages.legacy_580.mod (nvidiaModules "legacy_580" false);
    pkgs.runCommand "cachyos-eac-bin-packages" { nativeBuildInputs = [ pkgs.kmod ]; } ''
      for package in ${nvidiaPackages.production.open} ${nvidiaPackages.legacy_580.mod}; do
        read -r release _ < <(modinfo -F vermagic "$package/lib/modules/${kernel.modDirVersion}/extramodules/nvidia.ko.zst")
        test "$release" = ${kernel.modDirVersion}
      done

      module=$(find ${localModule}/lib/modules -name 'v4l2loopback.ko*' ! -name '*.cer')
      read -r release _ < <(modinfo -F vermagic "$module")
      test "$release" = ${kernel.modDirVersion}
      touch "$out"
    '';

  cachyos-eac-bin = pkgs.testers.runNixOSTest {
    name = "cachyos-eac-bin";
    nodes.machine.imports = [
      eacKernelConfig
      eacTestAddons
      vmConfig
    ];
    testScript = ''
      start_all()
      machine.wait_for_unit("multi-user.target")
      ${checkEacRuntime}
      machine.succeed("zpool create scratch /dev/vdb")
      machine.succeed("zpool export scratch")
      machine.succeed("zpool import scratch")
      machine.succeed("zpool destroy scratch")
    '';
  };

  cachyos-eac-systemd-boot = pkgs.testers.runNixOSTest {
    name = "cachyos-eac-systemd-boot";
    nodes.machine =
      { pkgs, ... }:
      {
        imports = [
          chaotic.nixosModules.cachyos-eac
          vmConfig
        ];
        chaotic.cachyos-eac.enable = true;
        system.switch.enable = true;
        nix.enable = true;
        boot.loader.efi.canTouchEfiVariables = true;
        virtualisation.useBootLoader = true;
        virtualisation.useEFIBoot = true;
        virtualisation.tpm.enable = true;
        virtualisation.additionalPaths = [
          pkgs.systemd-boot-cachyos-signed
          pkgs.systemd-boot-cachyos-signed.certificate
        ];
        environment.etc."machine-id".text = "1234567890abcdef1234567890abcdef\n";
        environment.systemPackages = [
          pkgs.linux_cachyos-eac-bin.enroll
          pkgs.sbctl
          pkgs.sbsigntool
          pkgs.tpm2-tools
        ];
        specialisation.eac.configuration.imports = [ eacTestAddons ];
      };

    testScript = ''
      import ssl

      source = "${pkgs.systemd-boot-cachyos-signed}/systemd-bootx64.efi.signed"
      stock = "${pkgs.systemd_cachyos-eac}/lib/systemd/boot/efi/systemd-bootx64.efi"
      cert = "${pkgs.systemd-boot-cachyos-signed.certificate}"
      loader = "/boot/EFI/systemd/systemd-bootx64.efi"
      fallback = "/boot/EFI/BOOT/BOOTX64.EFI"

      def check_installed_loader():
          machine.succeed(f"cmp {source} {stock}.signed")
          machine.succeed(f"cmp {source} {loader}")
          machine.succeed(f"cmp {source} {fallback}")
          machine.succeed(f"sbverify --cert {cert} {loader}")

      machine.start(allow_reboot=True)
      machine.wait_for_unit("multi-user.target")

      with subtest("Install and replace the EFI loader"):
          check_installed_loader()
          machine.succeed(f"cp {stock} {loader}", f"cp {stock} {fallback}")
          machine.succeed("NIXOS_INSTALL_BOOTLOADER=1 /run/current-system/bin/switch-to-configuration boot")
          check_installed_loader()
          machine.succeed("/run/current-system/bin/switch-to-configuration boot")
          check_installed_loader()

      with subtest("Boot the EAC specialisation with Secure Boot"):
          entry = machine.succeed("grep -l '^title .* (eac) ' /boot/loader/entries/nixos-*.conf").strip()
          kernel_path = machine.succeed(f"sed -n 's/^linux //p' {entry}").strip()
          initrd_path = machine.succeed(f"sed -n 's/^initrd //p' {entry}").strip()
          machine.succeed(f"cmp ${kernel}/bzImage /boot{kernel_path}")
          machine.succeed("sbctl create-keys")
          machine.succeed("sbctl enroll-keys --yes-this-might-brick-my-machine")
          # Give the authenticated EFI writes distinct timestamps.
          machine.succeed("sleep 2")
          machine.succeed("enroll-cachyos-eac")
          assert "already enrolled" in machine.succeed("enroll-cachyos-eac")
          machine.succeed("test ! -e /var/lib/sbctl/keys/custom/db/cachyos-eac-ca.der")
          machine.succeed(f"bootctl set-oneshot {entry.rsplit('/', 1)[1]}")
          machine.reboot()
          machine.wait_for_unit("easyanticheat_eos.socket")
          machine.wait_for_unit("multi-user.target")
          status = machine.succeed("bootctl status")
          assert "Secure Boot: enabled (user)" in status, status
          check_installed_loader()

      with subtest("Check the measured boot event log"):
          machine.succeed("test $(cat /sys/class/tpm/tpm0/tpm_version_major) = 2")
          event_log = "/sys/kernel/security/tpm0/binary_bios_measurements"
          events = machine.succeed(f"tpm2_eventlog {event_log}").split("\n- EventNum:")
          cert_hex = ssl.PEM_cert_to_DER_cert(machine.succeed(f"cat {cert}")).hex()
          assert any(
              "EventType: EV_EFI_VARIABLE_AUTHORITY" in event and cert_hex in event
              for event in events
          ), "Missing CachyOS CA in the TPM verification authority events"

          for path in (loader.removeprefix("/boot"), kernel_path):
              efi_path = path.replace("/", "\\").encode("utf-16-le").hex()
              assert any(
                  "EventType: EV_EFI_BOOT_SERVICES_APPLICATION" in event and efi_path in event
                  for event in events
              ), f"Missing TPM image measurement for {path}"

          measured_options = [
              event.replace(r"\0", "") for event in events
              if "PCRIndex: 12\n" in event and "EventType: EV_IPL\n" in event
          ]
          expected_options = ${builtins.toJSON expectedKernelParams}
          assert any(all(arg in event for arg in expected_options) for event in measured_options), (
              "Missing TPM measurement of the EAC kernel command line"
          )

          initrd_digest = machine.succeed(f"sha256sum /boot{initrd_path}").split()[0]
          assert any(
              "PCRIndex: 9\n" in event and "Linux initrd".encode().hex() in event and initrd_digest in event
              for event in events
          ), "Missing TPM measurement of the installed initrd"

      ${checkEacRuntime}
    '';
  };
}
