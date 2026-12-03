#!/usr/bin/env python3
"""Verify diskBack startup files and ELF dependencies inside a newc archive."""

import argparse
import hashlib
import json
import posixpath
import re
import stat
import subprocess
import tempfile
from pathlib import Path


def read_newc(archive):
    offset = 0
    entries = {}
    while offset + 110 <= len(archive):
        header = archive[offset:offset + 110]
        if header[:6] != b"070701":
            raise ValueError(f"invalid newc header at byte {offset}")
        fields = [int(header[index:index + 8], 16) for index in range(6, 110, 8)]
        mode, uid, gid, size, name_size = (fields[i] for i in (1, 2, 3, 6, 11))
        offset += 110
        if not name_size or archive[offset + name_size - 1:offset + name_size] != b"\0":
            raise ValueError("invalid newc entry name")
        name = archive[offset:offset + name_size - 1].decode()
        if name == "TRAILER!!!":
            return entries
        if name.startswith("/") or ".." in name.split("/"):
            raise ValueError(f"unexpected newc path {name}")
        offset = (offset + name_size + 3) & ~3
        if offset + size > len(archive):
            raise ValueError(f"truncated entry {name}")
        name = posixpath.normpath("/" + name)
        if name in entries:
            raise ValueError(f"duplicate newc entry {name}")
        entries[name] = (mode, uid, gid, archive[offset:offset + size])
        offset = (offset + size + 3) & ~3
    raise ValueError("newc trailer is missing")


def resolve(entries, name, links=0):
    if links > 32:
        return None
    parts = name.strip("/").split("/")
    for index in range(1, len(parts) + 1):
        prefix = "/" + "/".join(parts[:index])
        entry = entries.get(prefix)
        if entry and stat.S_ISLNK(entry[0]):
            target = entry[3].decode()
            target = posixpath.join(posixpath.dirname(prefix), target, *parts[index:])
            return resolve(entries, posixpath.normpath(target), links + 1)
    return entries.get(name)


def verify_archive(path, commands, manifest):
    entries = read_newc(path.read_bytes())
    for name in ("/init", "/sbin/init", "/bin/bash", "/bin/login", "/etc/init.d/rcS2"):
        entry = resolve(entries, name)
        if not entry or not entry[0] & 0o111 or entry[1:3] != (0, 0):
            raise ValueError(f"startup entry missing, has wrong ownership, or is not executable: {name}")
    if not stat.S_ISCHR(entries.get("/dev/console", (0,))[0]):
        raise ValueError("rootfs is missing the /dev/console character device")

    executable_dirs = ("/bin", "/sbin", "/usr/bin", "/usr/sbin", "/usr/local/bin", "/usr/local/sbin")
    failures = []
    for line in commands.read_text().splitlines():
        command = line.strip()
        if command and not command.startswith("#"):
            if not any((entry := resolve(entries, f"{directory}/{command}")) and entry[0] & 0o111
                       for directory in executable_dirs):
                failures.append(f"missing executable {command}")

    with tempfile.TemporaryDirectory(prefix="diskback-readelf-") as temp:
        elf = Path(temp) / "elf"
        for name, (_, _, _, data) in entries.items():
            if not data.startswith(b"\x7fELF"):
                continue
            elf.write_bytes(data)
            headers = subprocess.check_output(["readelf", "-W", "-l", "-d", str(elf)], text=True)
            if match := re.search(r"Requesting program interpreter: (.*?)\]", headers):
                if not resolve(entries, match[1]):
                    failures.append(f"{name}: missing interpreter {match[1]}")
            search = ["/lib", "/lib64", "/usr/lib", "/usr/lib64"]
            for path in re.findall(r"\((?:RUNPATH|RPATH)\).*?\[(.*?)\]", headers):
                search.extend(part.replace("${ORIGIN}", posixpath.dirname(name))
                              .replace("$ORIGIN", posixpath.dirname(name)) for part in path.split(":"))
            for library in re.findall(r"Shared library: \[(.*?)\]", headers):
                if not any(resolve(entries, posixpath.normpath(f"{directory}/{library}")) for directory in search):
                    failures.append(f"{name}: unresolved {library}")
    if failures:
        raise ValueError("\n".join(failures))
    if manifest:
        firmware = {name: hashlib.sha256(data).hexdigest()
                    for name, (mode, _, _, data) in sorted(entries.items())
                    if name.startswith(("/lib/firmware/", "/usr/lib/firmware/")) and stat.S_ISREG(mode)}
        manifest.write_text(json.dumps({"newc_entries": len(entries), "firmware_sha256": firmware},
                                       indent=2) + "\n")
    print(f"rootfs: {len(entries)} newc entries, required executables and ELF link dependencies verified")


def verify_overlay(path):
    for file in path.rglob("*"):
        if file.is_file() and not file.is_symlink():
            with file.open("rb") as contents:
                magic = contents.read(4)
            if magic in (b"\x7fELF", b"\xfe\xed\xfa\xce") or magic.startswith(b"MZ"):
                raise ValueError(f"precompiled executable in overlay: {file}")
    print("overlay: no ELF or PE payloads")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, nargs="?")
    parser.add_argument("commands", type=Path, nargs="?")
    parser.add_argument("--overlay", type=Path)
    parser.add_argument("--manifest", type=Path)
    args = parser.parse_args()
    try:
        if args.overlay:
            verify_overlay(args.overlay)
        elif args.archive and args.commands:
            verify_archive(args.archive, args.commands, args.manifest)
        else:
            parser.error("provide an overlay or an archive and required commands file")
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"diskBack rootfs: {error}") from error
