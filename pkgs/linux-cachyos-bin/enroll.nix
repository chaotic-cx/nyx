{
  lib,
  bash,
  coreutils,
  jq,
  openssl,
  sbctl,
  writeShellApplication,
  yq-go,
  eacCertificate,
}:
writeShellApplication {
  name = "enroll-cachyos-eac";
  runtimeInputs = [
    coreutils
    jq
    openssl
    sbctl
    yq-go
  ];
  text = ''
    export NYX_EAC_CERTIFICATE=${eacCertificate}
    exec ${lib.getExe bash} ${./enroll-eac-keys.sh} "$@"
  '';
}
