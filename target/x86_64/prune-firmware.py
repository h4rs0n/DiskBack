#!/usr/bin/env python3
"""Prune legacy BNX2X firmware when the boot kernel identifies its replacements."""

import argparse
import lzma
from pathlib import Path
import re
import struct

MAX_KERNEL_SIZE = 128 * 1024 * 1024
MAX_DECODER_MEMORY = 256 * 1024 * 1024


def bnx2x_firmware(kernel):
    # The x86 boot header points to the compressed ELF payload.
    with kernel.open("rb") as image:
        header = image.read(0x250)
        if (len(header) != 0x250 or header[0x202:0x206] != b"HdrS"
                or struct.unpack_from("<H", header, 0x206)[0] < 0x208):
            return set()
        setup_size = ((header[0x1f1] or 4) + 1) * 512
        offset, length = struct.unpack_from("<II", header, 0x248)
        if not 0 < length <= MAX_KERNEL_SIZE:
            return set()
        image.seek(setup_size + offset)
        payload = image.read(length)

    decoder = lzma.LZMADecompressor(format=lzma.FORMAT_XZ, memlimit=MAX_DECODER_MEMORY)
    data = decoder.decompress(payload, max_length=MAX_KERNEL_SIZE)
    if not decoder.eof or not data.startswith(b"\x7fELF"):
        return set()
    names = re.findall(rb"bnx2x/(bnx2x-[a-z0-9.-]{1,64}\.fw)\x00", data)
    return {name.decode("ascii") for name in names}


def prune(root, kernel):
    firmware = root / "lib/firmware/bnx2x"
    if not firmware.is_dir():
        return
    try:
        requested = bnx2x_firmware(kernel)
    except (FileNotFoundError, lzma.LZMAError):
        return

    variants = ("e1", "e1h", "e2")
    retained = {f"bnx2x-{variant}-7.13.{revision}.0.fw"
                for variant in variants for revision in (15, 21)}
    if requested != retained:
        return
    for name in retained:
        path = firmware / name
        if not path.is_file() or path.is_symlink():
            return
    for variant in variants:
        for revision in (1, 11):
            (firmware / f"bnx2x-{variant}-7.13.{revision}.0.fw").unlink(missing_ok=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", type=Path)
    parser.add_argument("kernel", type=Path)
    args = parser.parse_args()
    prune(args.root, args.kernel)
