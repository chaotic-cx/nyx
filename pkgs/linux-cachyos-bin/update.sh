#!/usr/bin/env bash
set -euo pipefail

repo=$1
shift
source_tag=
if (($#)); then
  if [[ $# != 2 || $1 != --source-tag ]]; then
    echo "Usage: $0 [--source-tag TAG]" >&2
    exit 2
  fi
  source_tag=$2
fi

package_dir=pkgs/linux-cachyos-bin
manifest=$package_dir/manifest.json
archive=https://archive.cachyos.org/archive/cachyos
work=$(mktemp -d "$package_dir/.update.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

curl -fsSL "$repo/cachyos.db" -o "$work/cachyos.db"
mkdir "$work/db"
tar --zstd -xf "$work/cachyos.db" -C "$work/db"
awk '
  $0 == "%NAME%"      { getline name }
  $0 == "%VERSION%"   { getline version }
  $0 == "%FILENAME%"  { getline filename }
  $0 == "%SHA256SUM%" { getline hash }
  ENDFILE { print name, version, filename, hash }
' "$work"/db/*/desc >"$work/packages"

while read -r key name; do
  read -r pkg_version file hash < <(awk -v name="$name" '$1 == name { print $2, $3, $4; exit }' "$work/packages")
  hash=$(nix hash convert --hash-algo sha256 --to sri "$hash")
  jq -n --arg key "$key" --arg file "$file" --arg hash "$hash" --arg version "$pkg_version" '
    {($key): ({$file, $hash} + if $key == "bootloader" then {$version} else {} end)}
  '
done >"$work/pins" <<'PACKAGES'
kernel linux-cachyos-eac
headers linux-cachyos-eac-headers
nvidia-open linux-cachyos-eac-nvidia-open
nvidia-580xx linux-cachyos-eac-nvidia-580xx
r8125 linux-cachyos-eac-r8125
zfs linux-cachyos-eac-zfs
certificate cachyos-eac-signing-key
bootloader systemd-boot-cachyos-signed
PACKAGES

jq -s add "$work/pins" >"$work/packages.json"
if [[ -z $source_tag ]] && jq -e --slurpfile pins "$work/packages.json" '.packages == $pins[0]' "$manifest" >/dev/null; then
  exit 0
fi

pkg_version=$(awk '$1 == "linux-cachyos-eac" { print $2; exit }' "$work/packages")
old_version=$(jq -r .pkgVersion "$manifest")
version=${pkg_version##*:}
version=${version%-*}

if [[ -z $source_tag ]]; then
  if [[ $old_version == "$pkg_version" ]]; then
    source_tag=$(jq -r .source.tag "$manifest")
  else
    # Reuse Nyx's source release for this kernel version when available.
    source_tag=$(jq -r --arg version "$version" '
      .linux | select(.version == $version) | "cachyos-\(.version)-\(.tagrel)"
    ' pkgs/linux-cachyos/manifest.json)
    source_tag=${source_tag:-cachyos-${pkg_version##*:}}
  fi
fi

if [[ $(jq -r .source.tag "$manifest") == "$source_tag" ]]; then
  source_hash=$(nix hash convert --hash-algo sha256 --to sri "$(jq -r .source.hash "$manifest")")
else
  source_url="https://github.com/CachyOS/linux/releases/download/$source_tag/$source_tag.tar.gz"
  if ! curl -fsSL "$source_url" -o "$work/source.tar.gz"; then
    echo "Could not fetch $source_tag. Use --source-tag TAG for a different source release." >&2
    exit 1
  fi
  source_hash=$(nix hash file --type sha256 --sri "$work/source.tar.gz")
fi

fetch_package() {
  local file url
  file=$(jq -r --arg key "$1" '.[$key].file' "$work/packages.json")
  for url in "$archive/$file" "$repo/$file"; do
    if curl -fsSL "$url" -o "$work/$1" && zstd --test --quiet "$work/$1"; then
      return 0
    fi
  done
  echo "Could not fetch $file from $archive or $repo" >&2
  return 1
}

module_version() {
  fetch_package "$1"
  tar --zstd --wildcards -xOf "$work/$1" "usr/lib/modules/*/extramodules/$2.ko.zst" |
    zstd -dc >"$work/module.ko"
  modinfo -F version "$work/module.ko"
}

fetch_package headers
tar --zstd --wildcards -xOf "$work/headers" 'usr/lib/modules/*/build/.config' >"$work/config"
mod_dir_version=$(tar --zstd --wildcards -xOf "$work/headers" 'usr/lib/modules/*/build/include/config/kernel.release')
nvidia_open=$(module_version nvidia-open nvidia)
nvidia_580=$(module_version nvidia-580xx nvidia)
zfs=$(module_version zfs zfs)

# The signed 580xx module version may be newer than Nixpkgs' userspace.
nvidia_580_version="${nvidia_580%%-*}"
nvidia_580_userspace_hash=$(
  nix-prefetch-url --type sha256 \
    "https://us.download.nvidia.com/XFree86/Linux-x86_64/$nvidia_580_version/NVIDIA-Linux-x86_64-$nvidia_580_version.run" |
    xargs nix-hash --to-sri --type sha256
)

jq -n \
  --arg version "$version" \
  --arg pkgVersion "$pkg_version" \
  --arg modDirVersion "$mod_dir_version" \
  --arg nvidiaOpenVersion "${nvidia_open%%-*}" \
  --arg nvidia580Version "$nvidia_580_version" \
  --arg nvidia580UserspaceHash "$nvidia_580_userspace_hash" \
  --arg zfsVersion "${zfs%%-*}" \
  --arg tag "$source_tag" \
  --arg hash "$source_hash" \
  --slurpfile pins "$work/packages.json" '
  {$version, $pkgVersion, $modDirVersion, $nvidiaOpenVersion, $nvidia580Version,
   $nvidia580UserspaceHash, $zfsVersion, source: {$tag, $hash}, packages: $pins[0]}
' >"$work/manifest.json"
if cmp -s "$work/config" "$package_dir/config" && cmp -s "$work/manifest.json" "$manifest"; then
  exit 0
fi

mv "$work/config" "$package_dir/config"
mv "$work/manifest.json" "$manifest"

message="linux_cachyos-eac-bin: $old_version -> $pkg_version"
if [[ $old_version == "$pkg_version" ]]; then
  message="linux_cachyos-eac-bin: refresh package pins"
fi
git commit --only -m "$message" -- "$manifest" "$package_dir/config"
