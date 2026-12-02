"""Refresh the signed CachyOS EAC release from the baseline pacman repository."""

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tarfile
import tempfile

BASE_NAME = "linux-cachyos-eac"
KEYRING_SOURCE = "https://raw.githubusercontent.com/CachyOS/CachyOS-PKGBUILDS/master/cachyos-keyring"
PACKAGE_NAMES = {
    "kernel": BASE_NAME,
    "headers": f"{BASE_NAME}-headers",
    "nvidia-open": f"{BASE_NAME}-nvidia-open",
    "nvidia-580xx": f"{BASE_NAME}-nvidia-580xx",
    "r8125": f"{BASE_NAME}-r8125",
    "zfs": f"{BASE_NAME}-zfs",
    "certificate": "cachyos-eac-signing-key",
    "bootloader": "systemd-boot-cachyos-signed",
}


def run(*args, **kwargs):
    return subprocess.run(args, check=True, **kwargs)


def download(repo, filename, output):
    run("curl", "-fsSL", "--retry", "3", f"{repo}/{filename}", "-o", output)


def repo_entries(repo, work):
    compressed = work / "cachyos.db"
    download(repo, compressed.name, compressed)
    uncompressed = work / "cachyos.tar"
    with uncompressed.open("wb") as out:
        run("zstd", "-dc", compressed, stdout=out)
    entries = {}
    with tarfile.open(uncompressed) as db:
        for member in db:
            if Path(member.name).name != "desc":
                continue
            text = db.extractfile(member).read().decode()
            fields = {}
            for section in text.strip().split("\n\n"):
                field, *values = section.splitlines()
                fields[field.strip("%")] = values[0]
            if fields["NAME"] in PACKAGE_NAMES.values():
                entries[fields["NAME"]] = fields
    return entries


def fetch_release(repo, work):
    entries = repo_entries(repo, work)
    key = work / "cachyos.asc"
    download(KEYRING_SOURCE, "cachyos.gpg", key)
    keyring = work / "cachyos.gpg"
    run("gpg", "--no-options", "--homedir", work, "--batch", "--dearmor", "--output", keyring, key)
    pins = {}
    directories = {}
    for name, pkgname in PACKAGE_NAMES.items():
        entry = entries[pkgname]
        filename = entry["FILENAME"]
        archive = work / filename
        signature = work / f"{filename}.sig"
        download(repo, filename, archive)
        download(repo, signature.name, signature)
        run("gpgv", "--homedir", work, "--keyring", keyring, signature, archive)
        with archive.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        if digest != entry["SHA256SUM"]:
            raise ValueError(f"{filename} differs from the repository checksum")
        directory = work / name
        directory.mkdir()
        run("tar", "--zstd", "-xf", archive, "-C", directory)
        pins[name] = {"file": filename, "hash": digest}
        if name == "bootloader":
            pins[name]["version"] = entry["VERSION"]
        directories[name] = directory
    return pins, directories, entries[BASE_NAME]["VERSION"]


def validate_release(pins, directories, pkg_version, extract_ikconfig):
    kernel_tree, = (directories["kernel"] / "usr/lib/modules").iterdir()
    release = kernel_tree.name
    image = kernel_tree / "vmlinuz"
    certificate = directories["certificate"] / "usr/share/cachyos-eac/cachyos-eac-ca.crt"
    run("sbverify", "--cert", certificate, image)
    bootloader = directories["bootloader"]
    bootloader_version = pins["bootloader"]["version"]
    if f"pkgver = {bootloader_version}" not in (bootloader / ".PKGINFO").read_text().splitlines():
        raise ValueError("The bootloader archive differs from the repository version")
    run("sbverify", "--cert", certificate, bootloader / "usr/lib/systemd/boot/efi/systemd-bootx64.efi.signed")

    manifest = {
        "version": pkg_version.split(":")[-1].rsplit("-", 1)[0],
        "pkgVersion": pkg_version,
        "modDirVersion": release,
    }
    version_fields = {
        "nvidia-open": ("nvidiaOpenVersion", "nvidia"),
        "nvidia-580xx": ("nvidia580Version", "nvidia"),
        "zfs": ("zfsVersion", "zfs"),
    }
    for name, directory in directories.items():
        if name in ("certificate", "bootloader"):
            continue
        pkginfo = (directory / ".PKGINFO").read_text().splitlines()
        if f"pkgver = {pkg_version}" not in pkginfo:
            raise ValueError(f"{name} has a different package release")
        tree, = (directory / "usr/lib/modules").iterdir()
        if tree.name != release:
            raise ValueError(f"{name} has a different module directory")
        if name in ("kernel", "headers"):
            continue
        if f"depend = {BASE_NAME}={pkg_version}" not in pkginfo:
            raise ValueError(f"{name} does not declare the matching kernel dependency")
        modules = sorted((tree / "extramodules").glob("*.ko.zst"))
        if not modules:
            raise ValueError(f"{name} has no modules")
        for module in modules:
            decoded = directory / module.stem
            with decoded.open("wb") as out:
                run("zstd", "-dc", module, stdout=out)
            vermagic = run("modinfo", "-F", "vermagic", decoded, capture_output=True).stdout
            with decoded.open("rb") as stream:
                stream.seek(-28, os.SEEK_END)
                signature_magic = stream.read()
            if vermagic.decode().split()[0] != release or signature_magic != b"~Module signature appended~\n":
                raise ValueError(f"{module.name} lacks a signature trailer or targets a different kernel")
            if name in version_fields:
                field, module_name = version_fields[name]
                if module.stem == f"{module_name}.ko":
                    version = run("modinfo", "-F", "version", decoded, capture_output=True).stdout.decode().strip()
                    manifest[field] = version.split("-")[0]
    for field, _ in version_fields.values():
        if not manifest.get(field):
            raise ValueError(f"{field} could not be read from the shipped module")
    header_tree = directories["headers"] / "usr/lib/modules" / release / "build"
    config = run("bash", extract_ikconfig, image, capture_output=True).stdout
    if config != (header_tree / ".config").read_bytes():
        raise ValueError("The embedded kernel config differs from the headers")
    if (header_tree / "include/config/kernel.release").read_text().strip() != release:
        raise ValueError("The prepared headers target a different release")
    return manifest, config


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("repo")
    parser.add_argument("extract_ikconfig", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--source-tag", help="CachyOS source tag when it differs from the package release")
    args = parser.parse_args()
    package_dir = Path("pkgs/linux-cachyos-bin")
    manifest_path = package_dir / "manifest.json"
    config_path = package_dir / "config"
    current = json.loads(manifest_path.read_text())

    with tempfile.TemporaryDirectory(prefix="nyx-cachyos-eac-") as work_dir:
        work = Path(work_dir)
        pins, directories, release = fetch_release(args.repo, work)
        manifest, config = validate_release(pins, directories, release, args.extract_ikconfig)
        tag = args.source_tag
        if tag is None and release == current["pkgVersion"]:
            tag = current["source"]["tag"]
        if tag is None:
            tag = f"cachyos-{release.split(':')[-1]}"
        if not re.fullmatch(rf"cachyos-{re.escape(manifest['version'])}-[0-9]+", tag):
            raise ValueError(f"Source tag {tag} does not match kernel {manifest['version']}")
        if tag == current["source"]["tag"]:
            manifest["source"] = current["source"]
        else:
            source = work / f"{tag}.tar.gz"
            download(f"https://github.com/CachyOS/linux/releases/download/{tag}", source.name, source)
            with source.open("rb") as stream:
                manifest["source"] = {"tag": tag, "hash": hashlib.file_digest(stream, "sha256").hexdigest()}
        manifest["configHash"] = hashlib.sha256(config).hexdigest()
        manifest["packages"] = pins
    if args.check:
        if manifest != current or config != config_path.read_bytes():
            raise SystemExit("Pinned CachyOS EAC release differs from the verified repository release")
        return
    directory_fd = os.open(package_dir, os.O_RDONLY | os.O_DIRECTORY)
    try:
        fcntl.flock(directory_fd, fcntl.LOCK_EX)
        if current != json.loads(manifest_path.read_text()):
            raise SystemExit("CachyOS EAC pins changed during verification. Run the updater again.")
        with tempfile.TemporaryDirectory(dir=package_dir) as staging:
            staged = Path(staging)
            (staged / "config").write_bytes(config)
            (staged / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
            previous_config = staged / "previous-config"
            os.link(config_path, previous_config)
            (staged / "config").replace(config_path)
            try:
                (staged / "manifest.json").replace(manifest_path)
            except OSError:
                previous_config.replace(config_path)
                raise
    finally:
        os.close(directory_fd)


if __name__ == "__main__":
    main()
