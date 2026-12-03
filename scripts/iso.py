#!/usr/bin/env python3
"""Create and inspect diskBack El Torito boot images."""

import argparse
from datetime import datetime, timezone
from hashlib import file_digest, sha256 as sha256_bytes
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile

SECTOR = 2048
C32 = ("ldlinux", "libcom32", "libgpl", "libmenu", "libutil", "vesamenu",
       "cat", "hdt", "reboot", "poweroff")
EFI_FILE = "efi/BOOT/BOOTX64.EFI"
INITRAMFS_LZMA = "initramfs.lzma"
INITRAMFS_XZ = "initramfs.xz"
LINUX_CONFIG = "build/linux-7.2.5/.config"


def run(*command, **kwargs):
    return subprocess.run([str(arg) for arg in command], check=True, **kwargs)


def sha256(path):
    with path.open("rb") as stream:
        return file_digest(stream, "sha256").hexdigest()


def project_digest(root):
    inputs = [root / name for name in ("Makefile", "Config.in", "external.desc", "external.mk", "sources.lock")]
    for directory in ("configs", "package", "target", "patches", "scripts"):
        inputs.extend(path for path in (root / directory).rglob("*")
                      if "__pycache__" not in path.parts and (path.is_file() or path.is_symlink()))
    checksum = sha256_bytes()
    for path in sorted(inputs):
        identity = os.readlink(path) if path.is_symlink() else sha256(path)
        checksum.update(f"{path.relative_to(root)}\0{path.lstat().st_mode:o}\0{identity}\n".encode())
    return checksum.hexdigest()


def le32(data, index):
    return int.from_bytes(data[index:index + 4], "little")


def boot_entries(iso):
    with iso.open("rb") as stream:
        catalog = None
        for sector in range(16, 64):
            stream.seek(sector * SECTOR)
            record = stream.read(SECTOR)
            if len(record) != SECTOR or record[1:6] != b"CD001":
                break
            if record[0] == 0 and record[7:39].rstrip(b"\0 ") == b"EL TORITO SPECIFICATION":
                catalog = le32(record, 71)
                break
            if record[0] == 255:
                break
        if not catalog:
            raise ValueError("El Torito boot record is missing")
        stream.seek(catalog * SECTOR)
        data = stream.read(SECTOR)

    if (len(data) != SECTOR or data[0] != 1 or data[30:32] != b"\x55\xaa"
            or sum(struct.unpack("<16H", data[:32])) & 0xFFFF):
        raise ValueError("invalid El Torito validation entry")
    entries = {}

    def add_entry(platform, position):
        record = data[position:position + 32]
        if len(record) != 32 or record[0] != 0x88 or record[1] != 0:
            raise ValueError(f"platform {platform:#x} has no bootable no-emulation entry")
        lba = le32(record, 8)
        if not lba or lba * SECTOR >= iso.stat().st_size or platform in entries:
            raise ValueError(f"invalid El Torito entry for platform {platform:#x}")
        entries[platform] = lba

    add_entry(data[1], 32)
    position = 64
    while position + 32 <= len(data) and data[position] in (0x90, 0x91):
        final = data[position] == 0x91
        platform = data[position + 1]
        count = int.from_bytes(data[position + 2:position + 4], "little")
        position += 32
        for _ in range(count):
            add_entry(platform, position)
            position += 32
        if final:
            break
    return entries


def check_pe(data):
    offset = le32(data, 0x3C)
    if (len(data) < 0x40 or data[:2] != b"MZ" or not offset
            or data[offset:offset + 6] != b"PE\0\0\x64\x86"
            or data[offset + 24:offset + 26] != b"\x0b\x02"
            or data[offset + 92:offset + 94] != b"\x0a\x00"):
        raise ValueError("BOOTX64.EFI is not an x86-64 EFI application")


def iso_extract(iso, path):
    for mode, name in ((["-R"], path), (["-J"], path), ([], path.upper() + ";1")):
        result = subprocess.run(["isoinfo", *mode, "-i", iso, "-x", name],
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        if result.returncode == 0 and result.stdout:
            return result.stdout
    raise ValueError(f"ISO file is missing: {path}")


def iso_initramfs(iso):
    try:
        return iso_extract(iso, f"/{INITRAMFS_XZ}")
    except ValueError:
        return iso_extract(iso, f"/{INITRAMFS_LZMA}")


def use_xz_initramfs(compression, buildroot, kernel_image):
    if compression == "lzma":
        return False
    if kernel_image:
        return compression == "xz"
    config = set((buildroot / LINUX_CONFIG).read_text().splitlines())
    has_xz = {"CONFIG_RD_XZ=y", "CONFIG_XZ_DEC_X86=y"} <= config
    if compression == "xz" and not has_xz:
        raise ValueError("The built kernel does not support XZ initramfs with the x86 filter")
    return has_xz


def check(iso, bios_only=False):
    entries = boot_entries(iso)
    expected = {0} if bios_only else {0, 0xEF}
    if set(entries) != expected:
        raise ValueError(f"El Torito platforms are {sorted(entries)}, expected {sorted(expected)}")
    if bios_only:
        print(f"{iso}: BIOS El Torito entry verified")
        return

    efi = iso_extract(iso, "/efiboot.img")
    with iso.open("rb") as stream:
        stream.seek(entries[0xEF] * SECTOR)
        if stream.read(len(efi)) != efi:
            raise ValueError("EFI catalog LBA does not match efiboot.img")
    with tempfile.TemporaryDirectory(prefix="diskback-fat-") as temporary:
        path = Path(temporary)
        fat = path / "efi.img"
        fat.write_bytes(efi)
        run("fsck.fat", "-n", fat, stdout=subprocess.DEVNULL)
        copied = path / "BOOTX64.EFI"
        run("mcopy", "-i", fat, "::/EFI/BOOT/BOOTX64.EFI", copied)
        check_pe(copied.read_bytes())
        outer = iso_extract(iso, f"/{EFI_FILE}")
        if outer != copied.read_bytes():
            raise ValueError("EFI boot program differs between the FAT image and the ISO tree")
    print(f"{iso}: BIOS, x86-64 UEFI, and EFI FAT filesystem verified")


def pack_image(board, images, boot, stage, output, tool, epoch, bios_only, kernel_image=None, *, use_xz=False):
    if kernel_image:
        with kernel_image.open("rb") as stream:
            stream.seek(0x1FE)
            header = stream.read(8)
        if header[:2] != b"\x55\xaa" or header[4:] != b"HdrS":
            raise ValueError(f"{kernel_image} is not an x86 Linux boot image")
    kernel = kernel_image or images / "bzImage"
    stage.parent.mkdir(parents=True, exist_ok=True)
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=stage.parent, prefix=f".{stage.name}-") as directory, \
            tempfile.TemporaryDirectory(dir=output.parent, prefix=".diskback-") as destination:
        tree = Path(directory) / "tree"
        shutil.copytree(board / "iso", tree)
        shutil.copyfile(kernel, tree / "bz7x2.5")
        initramfs = INITRAMFS_LZMA
        compression = ("--format=lzma", "-9")
        if use_xz:
            initramfs = INITRAMFS_XZ
            compression = ("--check=crc32", "--x86", "--lzma2=preset=9")
            for menu in (tree / "syslinux.cfg", tree / "efi/grub/menu.lst"):
                menu.write_text(menu.read_text().replace(INITRAMFS_LZMA, initramfs))
        with (tree / initramfs).open("wb") as compressed:
            run("xz", "--threads=1", *compression, "--stdout", images / "rootfs.cpio", stdout=compressed)
        (tree / "isolinux").mkdir()
        shutil.copyfile(images / "syslinux/isolinux.bin", tree / "isolinux/isolinux.bin")
        for name in C32:
            shutil.copyfile(images / "syslinux" / f"{name}.c32", tree / f"{name}.c32")
        shutil.copyfile(boot / "mt86p_810_x86_64", tree / "mt86p_810_x86_64")
        efi_options = []
        if not bios_only:
            loader = tree / EFI_FILE
            shutil.copyfile(boot / "BOOTX64.EFI", loader)
            check_pe(loader.read_bytes())
            fat = tree / "efiboot.img"
            with fat.open("wb") as stream:
                stream.truncate(16 * 1024 * 1024)
            run("mkfs.vfat", "--invariant", "-F", "16", "-n", "DISKBACK", "-i", "44424B31", fat)
            for item in tree.rglob("*"):
                os.utime(item, (epoch, epoch))
            prefix = []
            if tool == "xorriso":
                timestamp = datetime.fromtimestamp(epoch, timezone.utc).strftime("%Y-%m-%d %H:%M:%S")
                prefix = ["faketime", "-f", timestamp]
            run(*prefix, "mcopy", "-s", "-m", "-i", fat, tree / "efi", "::/")
            run(*prefix, "mcopy", "-m", "-i", fat, tree / "unifont.hex.gz", "::/")
            efi_options = ["-eltorito-alt-boot", "-e", "efiboot.img", "-no-emul-boot"]
        else:
            shutil.rmtree(tree / "efi")

        command = [tool]
        if tool == "xorriso":
            timestamp = datetime.fromtimestamp(epoch, timezone.utc).strftime("%Y%m%d%H%M%S00")
            command += ["-as", "mkisofs", f"--modification-date={timestamp}"]
        for item in [*tree.rglob("*"), tree]:
            os.utime(item, (epoch, epoch))
        candidate = Path(destination) / output.name
        run(*command, "-R", "-J", "-l", "-V", "DISKBACK", "-o", candidate,
            "-c", "isolinux/boot.cat", "-b", "isolinux/isolinux.bin",
            "-no-emul-boot", "-boot-load-size", "4", "-boot-info-table",
            *efi_options, tree)
        check(candidate, bios_only)
        component_hashes = {name: sha256(tree / name)
                            for name in ("bz7x2.5", initramfs, "isolinux/isolinux.bin",
                                         "mt86p_810_x86_64", EFI_FILE, "efiboot.img")
                            if (tree / name).is_file()}
        candidate.replace(output)
    print(f"diskBack ISO: {output}")
    return component_hashes


def write_manifest(args, epoch, component_hashes):
    directory = args.output.parent
    snapshots = directory / f"{args.output.stem}-configs"
    snapshots.mkdir(exist_ok=True)
    shutil.copyfile(args.buildroot / ".config", snapshots / "buildroot.config")
    if args.kernel_image:
        (snapshots / "linux.config").unlink(missing_ok=True)
    else:
        shutil.copyfile(args.buildroot / LINUX_CONFIG, snapshots / "linux.config")
    shutil.copyfile(args.buildroot / "build/busybox-1.38.0/.config", snapshots / "busybox.config")
    shutil.copyfile(args.buildroot / "diskback-packages.json", snapshots / "packages.json")
    compiler = sorted((args.buildroot / "host/bin").glob("x86_64-*-gcc"))[0]
    info = {
        "artifact": args.output.name,
        "artifact_sha256": sha256(args.output),
        "boot_profile": "bios" if args.bios_only else "bios+uefi",
        "build_profile": "migration" if args.migration else "prebuilt-kernel" if args.kernel_image else "source",
        "source_date_epoch": epoch,
        "sources_lock_sha256": sha256(args.lock),
        "project_inputs_sha256": project_digest(args.lock.parent),
        "project_revision": os.environ.get("DISKBACK_SOURCE_REVISION"),
        "sources": json.loads((args.sources / "manifest.json").read_text()),
        "toolchain": run(compiler, "--version", stdout=subprocess.PIPE, text=True).stdout.splitlines()[0],
        "iso_tool": args.tool,
        "components": component_hashes,
        "rootfs": json.loads((args.buildroot / "diskback-rootfs.json").read_text()),
        "package_manifest_sha256": sha256(snapshots / "packages.json"),
        "configs": {file.name: sha256(file) for file in sorted(snapshots.glob("*.config"))},
        "test_results": {"iso_structure": "passed"},
    }
    if args.kernel_image:
        info["prebuilt_kernel"] = {"filename": args.kernel_image.name, "sha256": component_hashes["bz7x2.5"]}
    (directory / f"{args.output.stem}.buildinfo.json").write_text(
        json.dumps(info, indent=2, sort_keys=True) + "\n")
    # Per-image checksums allow BIOS-only and migration outputs to coexist.
    checksum = "SHA256SUMS" if args.output.name == "diskBack.iso" else f"{args.output.stem}.sha256"
    (directory / checksum).write_text(f"{info['artifact_sha256']}  {args.output.name}\n")


def record_tests(iso, results):
    metadata = iso.with_suffix(".buildinfo.json")
    if not metadata.exists():
        return
    info = json.loads(metadata.read_text())
    if info["artifact_sha256"] != sha256(iso):
        raise ValueError("ISO differs from the build manifest")
    for category in ("boot", "storage"):
        info["test_results"][category] = json.loads((results / f"{category}-results.json").read_text())
    temporary = metadata.with_suffix(".json.tmp")
    temporary.write_text(json.dumps(info, indent=2, sort_keys=True) + "\n")
    temporary.replace(metadata)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="action", required=True)
    verify = commands.add_parser("check")
    verify.add_argument("iso", type=Path)
    verify.add_argument("--bios-only", action="store_true")
    tests = commands.add_parser("record-tests")
    tests.add_argument("iso", type=Path)
    tests.add_argument("results", type=Path)
    build = commands.add_parser("pack")
    for path in ("board", "images", "boot", "stage", "output", "lock", "sources", "buildroot"):
        build.add_argument(f"--{path}", type=Path, required=True)
    build.add_argument("--tool", choices=["xorriso", "genisoimage"], default="xorriso")
    build.add_argument("--bios-only", action="store_true")
    build.add_argument("--migration", action="store_true")
    build.add_argument("--kernel-image", type=Path)
    build.add_argument("--initramfs-compression", choices=("auto", "lzma", "xz"), default="auto")
    args = parser.parse_args()
    if args.action == "check":
        check(args.iso, args.bios_only)
    elif args.action == "record-tests":
        record_tests(args.iso, args.results)
    else:
        epoch = int(os.environ["SOURCE_DATE_EPOCH"])
        if epoch < 315532800:
            raise ValueError("SOURCE_DATE_EPOCH must be representable in FAT (1980 or later)")
        use_xz = use_xz_initramfs(args.initramfs_compression, args.buildroot, args.kernel_image)
        hashes = pack_image(args.board, args.images, args.boot, args.stage, args.output,
                            args.tool, epoch, args.bios_only, args.kernel_image, use_xz=use_xz)
        write_manifest(args, epoch, hashes)


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, KeyError, IndexError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"diskBack ISO: {error}") from error
