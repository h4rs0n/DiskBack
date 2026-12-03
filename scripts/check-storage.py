#!/usr/bin/env python3
"""Exercise the ISO userland on disposable QEMU disks."""

import argparse
import json
import lzma
from pathlib import Path
import shutil
import subprocess
import tempfile

from iso import iso_extract, iso_initramfs


HARDWARE_DISKS = (
    ("ahci", "ide-hd,bus=ide.0"),
    ("nvme", "nvme,serial=DISKBACK_NVME"),
    ("virtio_scsi", "scsi-hd,bus=test-scsi.0"),
    ("usb_storage", "usb-storage,bus=test-xhci.0,port=1"),
    ("uas", "scsi-hd,bus=test-uas.0"),
)


def add_hardware_disks(command, work):
    command.extend(["-device", "virtio-scsi-pci,id=test-scsi",
                    "-device", "qemu-xhci,id=test-xhci",
                    "-device", "usb-uas,id=test-uas,bus=test-xhci.0,port=2"])
    for name, device in HARDWARE_DISKS:
        image = work / f"{name}.raw"
        with image.open("wb") as stream:
            stream.truncate(64 * 1024 * 1024)
        command.extend(["-drive", f"if=none,id={name},file={image},format=raw",
                        "-device", f"{device},drive={name}"])


def guest(iso, work, result, mode, timeout, network, *, kernel_hardware=False):
    kernel = work / "bzImage"
    initrd = work / "test-initrd"
    kernel.write_bytes(iso_extract(iso, "/bz7x2.5"))
    cpio = lzma.decompress(iso_initramfs(iso))
    initrd.write_bytes(cpio)
    init_dir = work / "test-overlay"
    init_dir.mkdir(exist_ok=True)
    test_init = init_dir / "diskback-test-init"
    shutil.copyfile(Path(__file__).with_name("guest-storage.sh"), test_init)
    test_init.chmod(0o755)
    overlay_files = [test_init.name]
    if mode == "roundtrip":
        workflows = init_dir / "diskback-test-workflows"
        shutil.copyfile(Path(__file__).with_name("guest-workflows.sh"), workflows)
        workflows.chmod(0o755)
        overlay_files.append(workflows.name)
    with initrd.open("ab") as stream:
        subprocess.run(["cpio", "-o", "--quiet", "-H", "newc", "--owner=0:0"],
                       input=("\n".join(overlay_files) + "\n").encode(),
                       stdout=stream, cwd=init_dir, check=True)
    append = f"console=ttyS0,115200 rdinit=/diskback-test-init panic=1 diskback.test={mode}"
    if network:
        append += " diskback.test_network"
    if kernel_hardware:
        append += " diskback.test_kernel_hardware"
    command = ["qemu-system-x86_64", "-machine", "q35,accel=tcg", "-cpu", "max",
               "-m", "1024", "-smp", "2", "-nographic", "-monitor", "none", "-no-reboot",
               "-kernel", str(kernel), "-initrd", str(initrd), "-append", append,
               "-nic", "user,model=e1000" if network else "none"]
    for index, name in enumerate(("source", "restore", "images", "ntfs")):
        image = work / f"{name}.raw"
        if not image.exists() or index < 2:
            with image.open("wb") as stream:
                stream.truncate((512 if index == 2 else 192) * 1024 * 1024)
            if name == "ntfs":
                subprocess.run(["mkfs.ntfs", "-F", "-Q", str(image)], check=True,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        read_only = name == "ntfs" or (mode == "restore" and name == "images")
        options = ",readonly=on" if read_only else ""
        command.extend(["-drive", f"if=none,id={name},file={image},format=raw{options}",
                        "-device", f"virtio-blk-pci,drive={name},serial=DISKBACK_{name.upper()}"])
    if kernel_hardware:
        add_hardware_disks(command, work)
    with result.open("wb") as serial:
        subprocess.run(command, stdin=subprocess.DEVNULL, stdout=serial, stderr=subprocess.STDOUT,
                       timeout=timeout, check=True)
    log = result.read_text(errors="replace")
    if "DISKBACK_TEST_COMPLETE" not in log or "DISKBACK_TEST_FAILURE" in log:
        raise ValueError(f"{mode} did not complete; see {result}")
    required = [] if mode == "generate" else ["RAW", "PARTCLONE", "NTFS", "FSARCHIVER"]
    if mode == "roundtrip":
        required.append("WORKFLOWS")
    if network:
        required.append("NETWORK")
    if kernel_hardware:
        required.extend(name.upper() for name, _ in HARDWARE_DISKS)
    for feature in required:
        if f"DISKBACK_TEST_{feature}_OK" not in log:
            raise ValueError(f"{mode} did not verify {feature}; see {result}")
    return {feature.lower(): "passed" for feature in required}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("iso", type=Path)
    parser.add_argument("results", type=Path)
    parser.add_argument("--legacy-iso", type=Path)
    parser.add_argument("--no-network", action="store_true")
    parser.add_argument("--kernel-hardware", action="store_true",
                        help="also exercise AHCI, NVMe, VirtIO-SCSI, USB storage and UAS")
    parser.add_argument("--timeout", type=int, default=360)
    args = parser.parse_args()
    args.results.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="diskback-storage-") as temporary:
        work = Path(temporary)
        checks = guest(args.iso, work, args.results / "storage.log", "roundtrip",
                       args.timeout, not args.no_network, kernel_hardware=args.kernel_hardware)
        if args.legacy_iso:
            guest(args.legacy_iso, work, args.results / "legacy-backup.log",
                  "generate", args.timeout, False)
            checks["legacy_restore"] = guest(args.iso, work, args.results / "legacy-restore.log",
                                             "restore", args.timeout, False)
    (args.results / "storage-results.json").write_text(json.dumps(checks, indent=2) + "\n")
    print(f"diskBack storage regressions passed; logs in {args.results}")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.SubprocessError) as error:
        raise SystemExit(f"diskBack storage: {error}") from error
