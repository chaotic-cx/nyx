#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'EOF'
Enroll the CachyOS EAC CA in UEFI db with sbctl.

Run with an existing sbctl Secure Boot setup. The CA is appended to the
existing firmware database.
EOF
}

if (($# > 0)); then
  case "$1" in
  -h | --help)
    usage
    exit 0
    ;;
  *)
    usage >&2
    exit 2
    ;;
  esac
fi

certificate=${NYX_EAC_CERTIFICATE:?Run nix run .#linux_cachyos-eac-bin.enroll}
sbctl=$(command -v sbctl)

temporary_dir=$(mktemp -d)
trap 'rm -rf -- "$temporary_dir"' EXIT

keydir="$temporary_dir/keys"
mkdir -p "$keydir/custom/db"
der="$keydir/custom/db/cachyos-eac-ca.der"
openssl x509 -in "$certificate" -outform DER -out "$der"
certificate_bytes=$(base64 --wrap=0 "$der")

root_command=()
if ((EUID != 0)); then
  root_command=(sudo)
fi

"${root_command[@]}" "$sbctl" --json list-enrolled-keys >"$temporary_dir/enrolled-keys.json"

already_enrolled=$(jq --arg certificate "$certificate_bytes" \
  'if has("DB") then any(.DB[]?; .Raw == $certificate) else error("Missing sbctl DB") end' \
  "$temporary_dir/enrolled-keys.json")

if [[ "$already_enrolled" == true ]]; then
  printf 'CachyOS EAC CA already enrolled in UEFI db.\n'
  exit 0
fi

# Keep the existing key hierarchy and give sbctl a temporary custom db.
{
  if [[ -e /etc/sbctl/sbctl.conf ]]; then
    "${root_command[@]}" "$(command -v cat)" /etc/sbctl/sbctl.conf
  else
    printf '{}\n'
  fi
} >"$temporary_dir/original.conf"
existing_keydir=$(yq '.keydir // "/var/lib/sbctl/keys"' "$temporary_dir/original.conf")
ln -s -- "$existing_keydir"/{PK,KEK,db} "$keydir/"
EAC_SBCTL_KEYDIR="$keydir" yq '.keydir = strenv(EAC_SBCTL_KEYDIR) | del(.db_additions)' \
  "$temporary_dir/original.conf" >"$temporary_dir/sbctl.conf"

# sbctl's Landlock policy follows keydir and blocks links to the original keys.
"${root_command[@]}" "$sbctl" --disable-landlock --config "$temporary_dir/sbctl.conf" \
  enroll-keys --append --partial db --custom --ignore-immutable
