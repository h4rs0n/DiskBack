#!/usr/bin/env python3
"""Boot the optical image through firmware and verify the interactive dbak menu."""

import argparse
import json
import os
from pathlib import Path
import re
import select
import shutil
import subprocess
import tempfile
import time


def qmp(vm, command, arguments=None):
    request = {"execute": command}
    if arguments is not None:
        request["arguments"] = arguments
    vm.stdin.write(json.dumps(request).encode() + b"\n")
    vm.stdin.flush()
    while True:
        response = receive(vm)
        if "error" in response:
            raise ValueError(f"QMP {command}: {response['error']}")
        if "return" in response:
            return response["return"]


def receive(vm):
    ready, _, _ = select.select([vm.stdout], [], [], 15)
    if not ready:
        raise TimeoutError("QEMU monitor timed out")
    data = vm.stdout.readline()
    if not data:
        raise ValueError(f"QEMU monitor closed with status {vm.poll()}")
    return json.loads(data)


def key(vm, name):
    qmp(vm, "human-monitor-command", {"command-line": f"sendkey {name}"})
    time.sleep(0.25)


def recognize(path):
    result = subprocess.run(["tesseract", str(path), "stdout", "--psm", "11"],
                            capture_output=True, text=True, check=True)
    return re.sub(r"\s+", " ", result.stdout.lower())


def boot(iso, results, firmware, seconds, network=False, *, hdt=False):
    label = firmware + ("-hdt" if hdt else "-network" if network else "")
    with tempfile.TemporaryDirectory(prefix="diskback-qemu-") as temporary:
        args = ["qemu-system-x86_64", "-machine", "q35,accel=tcg", "-cpu", "max",
                "-m", "1024", "-smp", "2", "-boot", "d", "-cdrom", str(iso),
                "-display", "none", "-monitor", "none", "-qmp", "stdio",
                "-nic", "user,model=e1000" if network else "none",
                "-serial", f"file:{results / (label + '-serial.log')}"]
        if firmware == "uefi":
            code = os.environ.get("OVMF_CODE", "/usr/share/OVMF/OVMF_CODE_4M.fd")
            variables = os.environ.get("OVMF_VARS", "/usr/share/OVMF/OVMF_VARS_4M.fd")
            writable = Path(temporary) / "vars.fd"
            shutil.copyfile(variables, writable)
            args.extend(["-drive", f"if=pflash,format=raw,readonly=on,file={code}",
                         "-drive", f"if=pflash,format=raw,file={writable}"])
        with (results / f"{label}-qemu.log").open("wb") as stderr:
            with subprocess.Popen(args, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                                  stderr=stderr, bufsize=0) as vm:
                try:
                    receive(vm)
                    qmp(vm, "qmp_capabilities")
                    deadline = time.monotonic() + seconds
                    screenshot = results / f"{label}.ppm"
                    while time.monotonic() < deadline:
                        time.sleep(2)
                        qmp(vm, "screendump", {"filename": str(screenshot)})
                        screen = recognize(screenshot)
                        boot_menu = ("dbak boot menu" in screen
                                     or ("memtest" in screen and ("bz7x2.5" in screen
                                         or "hardware detection tool" in screen
                                         or "default screen resolution" in screen)))
                        if hdt:
                            if "pci devices" in screen and "switch to cli" in screen:
                                print(f"{label}: Hardware Detection Tool displayed")
                                return
                            if "failed to load" in screen:
                                raise ValueError(f"{label} failed to load; screenshot at {screenshot}")
                            if boot_menu:
                                key(vm, "z")
                                key(vm, "ret")
                            continue
                        if "keymap selection" in screen:
                            raise ValueError(f"{label} displayed a keyboard layout prompt; screenshot at {screenshot}")
                        if ("choose where to store or read your backup" in screen
                                or ("main menu" in screen and "dbak" in screen)
                                or all(label in screen for label in ("local backup", "network backup", "restore"))):
                            print(f"{label}: dbak main menu displayed")
                            return
                        if "basic instruction" in screen or ("option 1" in screen and "dbak" in screen):
                            for character in ("d", "b", "a", "k", "ret"):
                                key(vm, character)
                        elif ("accept these conditions" in screen or "firmware lines" in screen
                              or ("absolutely no warranty" in screen and "yes to proceed" in screen)
                              or boot_menu):
                            key(vm, "ret")
                    menu = "Hardware Detection Tool" if hdt else "dbak menu"
                    raise TimeoutError(f"{label} did not display the {menu}; screenshot at {screenshot}")
                finally:
                    if vm.poll() is None:
                        vm.terminate()
                        try:
                            vm.wait(timeout=10)
                        except subprocess.TimeoutExpired:
                            vm.kill()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("iso", type=Path)
    parser.add_argument("results", type=Path)
    parser.add_argument("--bios-only", action="store_true")
    parser.add_argument("--timeout", type=int, default=180)
    args = parser.parse_args()
    args.results.mkdir(parents=True, exist_ok=True)
    if not shutil.which("tesseract"):
        raise ValueError("tesseract is required to verify the optical boot menu")
    boot(args.iso.resolve(), args.results.resolve(), "bios", args.timeout, hdt=True)
    checks = {"bios_hdt": "passed"}
    for mode in ("bios",) if args.bios_only else ("bios", "uefi"):
        boot(args.iso.resolve(), args.results.resolve(), mode, args.timeout)
        checks[mode] = "passed"
    (args.results / "boot-results.json").write_text(json.dumps(checks, indent=2) + "\n")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"diskBack QEMU: {error}") from error
