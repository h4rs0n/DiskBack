#!/bin/sh
set -eu

root=$1

# The NFS client does not use the server's NFSv4 client tracking tools.
if grep -Fxq '# BR2_PACKAGE_NFS_UTILS_RPC_NFSD is not set' "$BR2_CONFIG"; then
    rm -f "$root/usr/sbin/nfsdcld" "$root/usr/sbin/nfsdclddb" "$root/usr/sbin/nfsdclnts"
fi

# Buildroot's host Python can be built without the lzma module.
/usr/bin/python3 "$(dirname "$0")/prune-firmware.py" "$root" "${DISKBACK_KERNEL_IMAGE:-$BINARIES_DIR/bzImage}"
