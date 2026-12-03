#!/bin/bash
# Run in a diskBack test guest connected to the isolated fixture network.
set -euo pipefail

work=$(mktemp -d)
cleanup() {
    if grep -Fq " $work/share " /proc/mounts; then
        umount "$work/share" || return
    fi
    rm -f -- "$work/expected" "$work/ftp" "$work/udp"
    rmdir "$work/share" "$work"
}
mkdir "$work/share"
trap cleanup EXIT
printf 'diskBack network fixture\n' > "$work/expected"

case "${1:-}" in
    shares)
        : "${FTP_HOST:?}" "${FTP_FILE:?}" "${CIFS_SHARE:?}" "${SSHFS_SHARE:?}" "${NFS_SHARE:?}"
        ftp_options=()
        if [[ -n ${FTP_USER:-} ]]; then
            ftp_options=(-u "$FTP_USER" -p "${FTP_PASSWORD:?}")
        fi
        timeout 60 ncftpget "${ftp_options[@]}" -c "$FTP_HOST" "$FTP_FILE" > "$work/ftp"
        cmp "$work/expected" "$work/ftp"
        echo 'FTP: fixture contents verified'

        timeout 60 mount -t cifs "$CIFS_SHARE" "$work/share" -o "ro,${CIFS_OPTIONS:-guest}"
        cmp "$work/expected" "$work/share/diskback-net-test.txt"
        umount "$work/share"
        echo 'SMB: fixture contents verified'

        timeout 60 sshfs "$SSHFS_SHARE" "$work/share" -o ro,BatchMode=yes
        cmp "$work/expected" "$work/share/diskback-net-test.txt"
        umount "$work/share"
        echo 'SSHFS: fixture contents verified'

        timeout 60 mount -t nfs "$NFS_SHARE" "$work/share" -o "ro,${NFS_OPTIONS:-vers=4}"
        cmp "$work/expected" "$work/share/diskback-net-test.txt"
        umount "$work/share"
        echo 'NFS: fixture contents verified'
        ;;
    udp-send)
        timeout 60 udp-sender --interface "${2:?set the fixture NIC}" -f "$work/expected"
        ;;
    udp-receive)
        timeout 60 udp-receiver --interface "${2:?set the fixture NIC}" -f "$work/udp"
        cmp "$work/expected" "$work/udp"
        echo 'UDPcast: fixture contents verified'
        ;;
    *)
        echo 'usage: check-shares.sh shares | udp-send INTERFACE | udp-receive INTERFACE' >&2
        exit 2
        ;;
esac
