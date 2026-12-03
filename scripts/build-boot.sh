#!/usr/bin/env bash
set -euo pipefail

src=$1
out=$2
legacy=$3
bios_only=$4
mkimage_patch=$(realpath "$(dirname "$0")/../patches/mkimage/0001-write-pe-optional-header-fields-directly.patch")
mkdir -p "$out"
exec 9>"$out/.lock"
flock 9
key=$(
    {
        sha256sum "$src/manifest.json" "$0" "$mkimage_patch"
        printf '%s\n' "$SOURCE_DATE_EPOCH" "$legacy" "$bios_only"
        cc --version
    } | sha256sum | cut -d ' ' -f 1
)
if [[ -f "$out/key" && $(cat "$out/key") == "$key" && -s "$out/mt86p_810_x86_64" ]] &&
   [[ "$bios_only" == 1 || -s "$out/BOOTX64.EFI" ]]; then
    exit 0
fi

work=$(mktemp -d "$out/.build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
if [[ -n "$legacy" ]]; then
    cd "$legacy"
    sha256sum -c "$(dirname "$0")/legacy-boot.sha256"
    cp mt86p_810_x86_64 "$work"
    if [[ "$bios_only" != 1 ]]; then
        cp efi/BOOT/BOOTX64.EFI "$work"
    fi
    cd "$out"
else
    cp -a "$src/memtest86plus" "$work/memtest"
    make -C "$work/memtest/build/x86_64" GIT=none mt86plus
    cp "$work/memtest/build/x86_64/mt86plus" "$work/mt86p_810_x86_64"
    if [[ "$bios_only" != 1 ]]; then
        cp -a "$src/grub4dos" "$src/mkimage" "$work/"
        (
            cd "$work/grub4dos"
            # Upstream configure generates version headers from the wall clock.
            sed -i 's/date -u +/date -u -d "@${SOURCE_DATE_EPOCH}" +/g' configure configure.ac
            touch -r configure.ac configure
            # Let configure select the freestanding stage2 compiler flags.
            env -u CFLAGS CPPFLAGS="${CPPFLAGS:+$CPPFLAGS }-std=gnu17" ./configure
            make -f Makefile all
            mkdir "$work/x86_64-efi"
            cp stage2/pre_stage2.exec "$work/x86_64-efi/kernel.img"
        )
        (
            cd "$work/mkimage"
            patch -p1 < "$mkimage_patch"
            PYTHON=python3 ./bootstrap --no-git --no-bootstrap-sync --skip-po --force --gnulib-srcdir="$src/gnulib"
            ./configure --disable-nls
            make
            ./mkimage -d "$work/x86_64-efi" -p /efi/grub -o "$work/BOOTX64.EFI" -O x86_64-efi
        )
    fi
fi

install -m 0644 "$work/mt86p_810_x86_64" "$out/mt86p_810_x86_64"
if [[ "$bios_only" != 1 ]]; then
    install -m 0644 "$work/BOOTX64.EFI" "$out/BOOTX64.EFI"
fi
printf '%s\n' "$key" > "$work/key"
mv -f "$work/key" "$out/key"
