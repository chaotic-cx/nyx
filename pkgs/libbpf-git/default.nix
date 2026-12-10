{ prev, gitOverride, ... }:

gitOverride {
  nyxKey = "libbpf_git";
  prev = prev.libbpf;

  manifestPath = "pkgs/libbpf-git/manifest.json";
  fetcher = "fetchFromGitHub";
  fetcherData = {
    owner = "libbpf";
    repo = "libbpf";
  };
  ref = "master";

  postOverride = prevAttrs: {
    patches = [ ];

    # gen_loader.c uses the kernel-internal BPF_JMP_A/BPF_JMP32_A helpers,
    # which the UAPI <linux/filter.h> shipped by glibc does not provide.
    postPatch = (prevAttrs.postPatch or "") + ''
      substituteInPlace src/gen_loader.c \
        --replace-fail '#include <linux/filter.h>' '#include <linux/filter.h>
      #ifndef BPF_JMP_A
      #define BPF_JMP_A(OFF) ((struct bpf_insn){ .code = BPF_JMP | BPF_JA, .off = OFF })
      #endif
      #ifndef BPF_JMP32_A
      #define BPF_JMP32_A(IMM) ((struct bpf_insn){ .code = BPF_JMP32 | BPF_JA, .imm = IMM })
      #endif'
    '';
  };
}
