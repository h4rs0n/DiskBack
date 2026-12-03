#!/bin/bash
set -euo pipefail

as_root=()
if (( EUID != 0 )); then
    as_root=(sudo)
fi

"${as_root[@]}" apt-get update
"${as_root[@]}" env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends \
    autoconf automake autopoint bc binutils bison build-essential ca-certificates cpio curl \
    diffutils dosfstools fakeroot faketime file flex g++-multilib gawk gcc-multilib genisoimage \
    gettext git gzip libelf-dev liblzma-dev libncurses-dev libssl-dev libtool mtools nasm \
    ntfs-3g ovmf patch perl pkgconf python3 qemu-system-x86 rsync sed tar tesseract-ocr \
    tesseract-ocr-eng texinfo unzip util-linux wget xorriso xz-utils zlib1g-dev zstd
