flakes: system:
let
  cachyosEacChecks = import ./cachyos-eac-bin.nix {
    inherit (flakes) nixpkgs;
    inherit system;
    chaotic = flakes.self;
  };
in
{
  all-in-one = import ./all-in-one.nix {
    inherit (flakes) nixpkgs;
    inherit system;
    chaotic = flakes.self;
  };
  inherit (cachyosEacChecks)
    cachyos-eac-bin
    cachyos-eac-bin-packages
    cachyos-eac-systemd-boot
    ;
}
