{
  lib,
  bpftools,
  makeLinuxHeaders,
  llvmPackages,
  libcap,
  linux_latest,
  kernel ? linux_latest,
  gcc,
}:

let
  # Linux 7.4 dropped the legacy classic BPF tools (bpf_asm, bpf_dbg,
  # bpf_jit_disasm) in favor of bpftool: torvalds/linux@b71326388a8a.
  hasLegacyBpfTools = lib.versionOlder kernel.version "7.4";
in

(bpftools.override {
  linuxHeaders =
    # Bumps to newer bpftools
    makeLinuxHeaders {
      inherit (kernel) src version patches;
    };
  # Enables "clang-bpf-co-re" feature
  inherit (llvmPackages) stdenv;
}).overrideAttrs
  (
    prevAttrs:
    {
      nativeBuildInputs = prevAttrs.nativeBuildInputs ++ [
        gcc
      ];
      buildInputs = prevAttrs.buildInputs ++ [
        # Enables "llvm" feature
        llvmPackages.llvm
        # Enables "libcap" feature
        libcap
      ];
    }
    // lib.optionalAttrs (!hasLegacyBpfTools) {
      buildFlags = [ "bpftool" ];
      installPhase = ''
        make -C bpftool install
      '';
    }
  )
