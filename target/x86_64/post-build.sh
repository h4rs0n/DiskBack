#!/bin/sh
set -eu

root=$1
# Keep Buildroot's accounts for rpcbind and other services.
grep -q '^dbak:' "$root/etc/passwd" || printf '%s\n' 'dbak:x:0:0:dbak console:/:/bin/bash' >> "$root/etc/passwd"
install -d -m 0755 "$root/mnt/local" "$root/mnt/network" "$root/var/lib/misc" "$root/var/run"
touch "$root/var/lib/misc/udhcpd.leases"

# The workflow scripts use these paths even when Buildroot installs tools under /usr.
ensure_path() {
    if [ ! -e "$root/$1" ] && [ -x "$root/$2" ]; then
        ln -sfn "/$2" "$root/$1"
    fi
}
ensure_path bin/bash usr/bin/bash
ensure_path bin/cat usr/bin/cat
ensure_path bin/ln usr/bin/ln
ensure_path bin/cp usr/bin/cp
ensure_path bin/dd usr/bin/dd
ensure_path bin/mount usr/bin/mount
ensure_path bin/umount usr/bin/umount
ensure_path sbin/mount.cifs usr/sbin/mount.cifs
ensure_path sbin/mount.nfs usr/sbin/mount.nfs
ensure_path sbin/mkdosfs sbin/mkfs.fat
