{
  lib,
  callPackage,
  rustPlatform,
  fetchFromGitHub,
  pkg-config,
  jscpdVersion,
}:

rustPlatform.buildRustPackage {
  pname = "jscpd";
  inherit (jscpdVersion) version cargoHash;

  src = fetchFromGitHub {
    owner = "kucherenko";
    repo = "jscpd";
    tag = "v${jscpdVersion.version}";
    inherit (jscpdVersion) hash;
  };

  sourceRoot = "source/rust";

  nativeBuildInputs = [ pkg-config ];

  # nixpkgs forces AWS_LC_SYS_USE_SYSTEM without providing a system AWS-LC.
  dontCargoUseSystemLibs = true;

  cargoBuildFlags = [
    "--package"
    "jscpd"
  ];

  doCheck = false;

  passthru.updateScript = callPackage ./update.nix { };

  meta = {
    description = "Copy/paste detector for programming source code";
    homepage = "https://jscpd.dev";
    changelog = "https://github.com/kucherenko/jscpd/blob/v${jscpdVersion.version}/rust/CHANGELOG.md";
    license = lib.licenses.mit;
    mainProgram = "jscpd";
    maintainers = with lib.maintainers; [ dr460nf1r3 ];
  };
}
