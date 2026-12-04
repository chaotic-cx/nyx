{
  writeShellScript,
  lib,
  coreutils,
  findutils,
  gnugrep,
  gnused,
  gawk,
  curl,
  jq,
  git,
  nix,
  nix-prefetch-git,
  moreutils,
  withUpdateScript,
}:

let
  path = lib.makeBinPath [
    coreutils
    curl
    findutils
    gnugrep
    gnused
    gawk
    jq
    moreutils
    git
    nix-prefetch-git
    nix
  ];

  variants = {
    stable = {
      manifestFile = "manifest.json";
      suffix = "";
      mainFlavor = "-lto";
      flavors = [
        "-gcc"
        "-lto"
        #-znver4 (we're not creating the config-nix for this one)
      ];
    };
    bmq = {
      manifestFile = "manifest-bmq.json";
      suffix = "-bmq";
      mainFlavor = "-bmq";
    };
    bore = {
      manifestFile = "manifest-bore.json";
      suffix = "-bore";
      mainFlavor = "-bore";
    };
    eevdf = {
      manifestFile = "manifest-eevdf.json";
      suffix = "-eevdf";
      mainFlavor = "-eevdf";
    };
    hardened = {
      manifestFile = "manifest-hardened.json";
      suffix = "-hardened";
      mainFlavor = "-hardened";
    };
    lts = {
      manifestFile = "manifest-lts.json";
      suffix = "-lts";
      mainFlavor = "-lts";
    };
    rc = {
      manifestFile = "manifest-rc.json";
      suffix = "-rc";
      mainFlavor = "-rc";
    };
    rt-bore = {
      manifestFile = "manifest-rt-bore.json";
      suffix = "-rt-bore";
      mainFlavor = "-rt-bore";
    };
    server = {
      manifestFile = "manifest-server.json";
      suffix = "-server";
      mainFlavor = "-server";
    };
  };

  major = variants.${withUpdateScript} or (throw "Unsupported update-script for linux-cachyos");

in

with major;

writeShellScript "update-cachyos" ''
  set -euo pipefail
  PATH=${path}

  echo "USING LOCAL UPDATE SCRIPT"

  srcJson="pkgs/linux-cachyos/${manifestFile}"

  localVer=$(jq -r .linux.version < "$srcJson")
  localTagrel=$(jq -r '.linux.tagrel // -1' < "$srcJson")

  fetch_pkgbuild() {
    curl -fsSL \
      "https://raw.githubusercontent.com/CachyOS/linux-cachyos/master/linux-cachyos${suffix}/PKGBUILD"
  }

  parse_version() {
    awk -F= '
      /^[[:space:]]*_major[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        major=$2
      }
      /^[[:space:]]*_minor[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        minor=$2
      }
      /^[[:space:]]*_rcver[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        rcver=$2
      }
      /^[[:space:]]*_ltsver[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        ltsver=$2
      }
      END {
        if (rcver != "") {
          print major "-" rcver
        } else if (ltsver != "") {
          print major "." ltsver
        } else {
          print major "." minor
        }
      }
    '
  }

  parse_tagrel() {
    awk -F= '
      /^[[:space:]]*_tagrel[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        print $2
        exit
      }
    '
  }

  parse_srctag() {
    awk -F= '
      /^[[:space:]]*_major[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        major=$2
      }
      /^[[:space:]]*_minor[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        minor=$2
      }
      /^[[:space:]]*_rcver[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        rcver=$2
      }
      /^[[:space:]]*_ltsver[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        ltsver=$2
      }
      /^[[:space:]]*_tagrel[[:space:]]*=/ {
        gsub(/[[:space:]]/, "", $2)
        tagrel=$2
      }
      END {
        if (rcver != "") {
          print "cachyos-" major "-" rcver "-" tagrel
        } else if (ltsver != "") {
          print "cachyos-" major "." ltsver "-" tagrel
        } else {
          print "cachyos-" major "." minor "-" tagrel
        }
      }
    '
  }

  pkgbuild=$(fetch_pkgbuild)

  latestVer=$(printf "%s\n" "$pkgbuild" | parse_version)
  latestTagrel=$(printf "%s\n" "$pkgbuild" | parse_tagrel)
  srcTag=$(printf "%s\n" "$pkgbuild" | parse_srctag)
  srcUrl="https://github.com/CachyOS/linux/releases/download/''${srcTag}/''${srcTag}.tar.gz"

  prefetch_git() {
    nix-prefetch-git --quiet "$@" | jq -r '.rev + " " + .hash'
  }

  update_kernel() {
    if [[ "$localVer" == "$latestVer" && "$localTagrel" == "$latestTagrel" ]]; then
      return
    fi

    latestHash=$(nix-prefetch-url --type sha256 "$srcUrl" \
      | xargs nix-hash --to-sri --type sha256)

    read -r configRev configHash < <(prefetch_git https://github.com/CachyOS/linux-cachyos.git)
    read -r patchesRev patchesHash < <(prefetch_git https://github.com/CachyOS/kernel-patches.git)

    jq \
      --arg latestVer "$latestVer" \
      --arg latestHash "$latestHash" \
      --argjson latestTagrel "$latestTagrel" \
      --arg configRev "$configRev" \
      --arg configHash "$configHash" \
      --arg patchesRev "$patchesRev" \
      --arg patchesHash "$patchesHash" \
      '
        .linux.version = $latestVer |
        .linux.hash = $latestHash |
        .linux.tagrel = $latestTagrel |
        .config.rev = $configRev |
        .config.hash = $configHash |
        .patches.rev = $patchesRev |
        .patches.hash = $patchesHash
      ' "$srcJson" | sponge "$srcJson"

    printf "%s\n" "$pkgbuild" | grep '^:' | jq -Rn '
      [inputs
      | capture(":\\s*\"\\$\\{(?<key>[a-zA-Z0-9_]+):=(?<value>.*)\\}\"$") // empty]
      | reduce .[] as $i ({}; .[$i.key] = $i.value)
    ' > pkgs/linux-cachyos/config-vars/cachyos${mainFlavor}.json

    ${lib.strings.concatMapStrings (flavor: ''
      out=$(nix build \
        ".#legacyPackages.x86_64-linux.linuxPackages_cachyos${flavor}.kernel.kconfigToNix" \
        --no-link --print-out-paths 2>/dev/null) || true

      if [ -n "$out" ] && [ -f "$out" ]; then
        cat "$out" > pkgs/linux-cachyos/config-nix/cachyos${flavor}.x86_64-linux.nix
      fi
    '') (major.flavors or [ mainFlavor ])}

    git commit --only -m \
      "linux_cachyos${suffix}: $localVer-$localTagrel -> $latestVer-$latestTagrel" -- \
      "$srcJson" pkgs/linux-cachyos/config-vars/cachyos${mainFlavor}.json \
      ${lib.escapeShellArgs (
        map (flavor: "pkgs/linux-cachyos/config-nix/cachyos${flavor}.x86_64-linux.nix") (
          major.flavors or [ mainFlavor ]
        )
      )}
  }

  update_zfs() {
    zfsRev=$(printf "%s\n" "$pkgbuild" | grep -Po 'zfs\.git#commit=\K[0-9a-f]{40}' || true)
    oldZfsRev=$(jq -r .zfs.rev "$srcJson")
    if [[ -z "$zfsRev" || "$zfsRev" == "$oldZfsRev" ]]; then
      return
    fi

    zfsPin=$(nix-prefetch-git --quiet https://github.com/CachyOS/zfs.git --rev "$zfsRev")
    zfsPath=$(jq -er .path <<< "$zfsPin")
    zfsVersion=$(awk '$1 == "Version:" { print $2; exit }' "$zfsPath/META")
    : "''${zfsVersion:?Missing ZFS version in META}"
    zfsHash=$(jq -er .hash <<< "$zfsPin")
    oldZfsVersion=$(jq -r --arg rev "''${oldZfsRev:0:8}" '.zfs.version // $rev' "$srcJson")
    jq --arg rev "$zfsRev" --arg hash "$zfsHash" --arg version "$zfsVersion" \
      '.zfs = {$rev, $hash, $version}' "$srcJson" | sponge "$srcJson"
    git commit --only -m "zfs_cachyos${suffix}: $oldZfsVersion -> $zfsVersion" -- "$srcJson"
  }

  update_kernel
  update_zfs
''
