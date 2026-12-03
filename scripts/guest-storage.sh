#!/bin/bash
set -Eeuo pipefail
export PATH=/usr/local/sbin:/usr/sbin:/usr/bin:/sbin:/bin
export LC_ALL=C

mount -t devtmpfs devtmpfs /dev
exec </dev/ttyS0 >/dev/ttyS0 2>&1
trap 'status=$?; echo "DISKBACK_TEST_FAILURE line=$LINENO status=$status" >&2; sync; poweroff -f' ERR

mount -t proc proc /proc
mount -t sysfs sysfs /sys
mkdir -p /run /mnt/images /mnt/test
mdev -s

for spec in "vda DISKBACK_SOURCE" "vdb DISKBACK_RESTORE" "vdc DISKBACK_IMAGES"; do
    read -r disk serial <<< "$spec"
    actual=$(cat "/sys/class/block/$disk/serial")
    [[ "$actual" == "$serial" ]]
done
[[ $(cat /sys/class/block/vdd/serial) == DISKBACK_NTFS ]]

source=/dev/vda
target=/dev/vdb
store=/dev/vdc
images=/mnt/images
mounted=/mnt/test
dbak_lib=/usr/lib/diskback
backup_dir=$dbak_lib/backup
fixture=/tmp/diskback-test-payload
printf 'diskBack backup and restore fixture\n' > "$fixture"

find_hardware_disk() {
    local expected_driver=$1 block node driver
    for block in /sys/class/block/sd* /sys/class/block/nvme*n*; do
        [[ -b "/dev/${block##*/}" ]] || continue
        node=$(readlink -f "$block")
        while [[ "$node" == /sys/devices/* ]]; do
            if [[ -L "$node/driver" ]]; then
                driver=$(readlink "$node/driver")
                if [[ "${driver##*/}" == "$expected_driver" ]]; then
                    printf '/dev/%s\n' "${block##*/}"
                    return
                fi
            fi
            node=${node%/*}
        done
    done
    return 1
}

check_hardware_disk() {
    local name=$1 driver=$2 disk attempt
    for attempt in {1..10}; do
        disk=$(find_hardware_disk "$driver") && break
        sleep 1
    done
    if [[ -z "$disk" ]]; then
        echo "No test disk bound to $driver" >&2
        return 1
    fi
    mke2fs -q -F -t ext4 "$disk"
    mount -t ext4 "$disk" "$mounted"
    cp "$fixture" "$mounted/fixture"
    umount "$mounted"
    mount -t ext4 -o ro "$disk" "$mounted"
    cmp "$fixture" "$mounted/fixture"
    umount "$mounted"
    echo "DISKBACK_TEST_${name}_OK"
}

if grep -Fqw diskback.test_kernel_hardware /proc/cmdline; then
    check_hardware_disk AHCI ahci
    check_hardware_disk NVME nvme
    check_hardware_disk VIRTIO_SCSI virtio_scsi
    check_hardware_disk USB_STORAGE usb-storage
    check_hardware_disk UAS uas
fi

case " $(cat /proc/cmdline) " in
    *" diskback.test=generate "*) mode=generate ;;
    *" diskback.test=restore "*) mode=restore ;;
    *) mode=roundtrip ;;
esac

if [[ "$mode" == roundtrip ]]; then
    /diskback-test-workflows --run
fi

if [[ "$mode" != restore ]]; then
    mke2fs -q -F -t ext4 -O '^orphan_file,^metadata_csum_seed' "$store"
    mount -t ext4 "$store" "$images"
else
    mount -t ext4 -o ro "$store" "$images"
fi

verify_filesystem() {
    local type=$1
    if [[ "$type" == ntfs ]]; then
        ntfs-3g -o ro "$target" "$mounted"
    else
        mount -t "$type" -o ro "$target" "$mounted"
    fi
    cmp "$fixture" "$mounted/fixture"
    if [[ "$type" == ext4 ]]; then
        [[ $(ls -ld "$mounted/fixture" | cut -d ' ' -f1) == -rw-r-----* ]]
    fi
    umount "$mounted"
}

check_backup_menu() (
    local test_dir=$1 test_image=$2
    local confirmation=1 mount_status=0
    local partlist="vda source off" tempfilelocalback="$test_dir/selection"
    local DIALOG=close_progress backtitle="Backup test"
    source "$backup_dir/menu.sh"
    f_radiolist() { printf 'vda\n' >&2; }
    f_compression_summary() { printf '%s level %s\n' "$1" "$2"; }
    f_yesno() { return "$confirmation"; }
    f_require_image_mount() { return "$mount_status"; }
    f_cpu_times() { :; }
    f_ram_usage() { :; }
    f_msgbox() { printf '%s\n' "$*" >&2; }
    f_textbox() { cat "$2" >>"$test_dir/error"; }
    close_progress() { read -r _ || :; return 1; }
    capture_progress() { cat >"$test_dir/gauge"; }
    restartcheck() {
        grep -Fxq 100 /tmp/time
        printf 'power action\n' >>"$test_dir/power"
    }

    if f_backup_image raw "$test_image" Zstd 3 Off; then return 1; fi
    [[ ! -e $test_image && ! -e $test_dir/power ]]
    confirmation=0 mount_status=1
    if f_backup_image raw "$test_image" Zstd 3 Off; then return 1; fi
    [[ ! -e $test_image && ! -e $test_dir/power ]]
    mount_status=0
    if f_backup_image raw "$test_dir/missing/image" Zstd 3 Off; then return 1; fi
    [[ -s $test_dir/error && ! -e $test_dir/power ]]
    DIALOG=capture_progress
    f_backup_image raw "$test_image" Zstd 3 Off
    local expected_ratio
    expected_ratio=$(LC_ALL=C awk -v input="$(blockdev --getsize64 /dev/vda)" -v output="$(stat -c %s "$test_image")" \
        'BEGIN { printf "Compression ratio (output / input): %.2f%%", 100 * output / input }')
    grep -Fxq 'Backup complete.' "$test_dir/gauge"
    grep -Fxq "$expected_ratio" "$test_dir/gauge"
    grep -Fxq "$expected_ratio" /tmp/time
    [[ -s $test_image && $(cat "$test_dir/power") == "power action" ]]
)

restore_test_image() (
    source "$dbak_lib/devices.sh"
    source "$dbak_lib/workflows/image.sh"
    f_image_transfer_progress() { :; }
    f_msgbox() { printf '%s\n' "$*" >&2; }
    f_textbox() { cat "$2" >&2; }
    f_run_image_restore "$@"
)

restore_test_btrfs_image() (
    local image_mount=$images localpath=/ localimagename=$1 partlist="vdb target off"
    local tempfilebtrfslog=/tmp/btrfs-xz.log tempfilelocalrest=/tmp/btrfs-xz.target
    local DIALOG=confirm backtitle="Btrfs restore test" completed=no
    source "$dbak_lib/workflows/image.sh"
    f_require_image_mount() { :; }
    f_radiolist() { printf 'vdb\n' >&2; }
    f_msgbox() { printf '%s\n' "$*" >&2; }
    f_textbox() { cat "$2" >&2; }
    confirm() { [[ $* == *'Compression: XZ'* ]]; }
    restartcheck() { completed=yes; }
    export TERM=vt100
    f_restore_btrfs
    [[ $completed == yes ]]
)

if [[ "$mode" != restore ]]; then
    mke2fs -q -F -t ext4 -O '^orphan_file,^metadata_csum_seed' "$source"
    mount -t ext4 "$source" "$mounted"
    cp "$fixture" "$mounted/fixture"
    chmod 640 "$mounted/fixture"
    umount "$mounted"
    if [[ "$mode" == roundtrip ]]; then
        backup_work=$(mktemp -d)
        check_backup_menu "$backup_work" "$images/raw.zst"
        "$backup_dir/image" raw "$fixture" "$images/raw image" None 3 Off "$backup_work"
        cmp "$fixture" "$images/raw image"
        "$backup_dir/image" raw "$fixture" "$images/raw split" Zstd 3 On "$backup_work"
        zstd -dc "$images/raw split.00" | cmp "$fixture" -
        "$backup_dir/image" raw "$source" "$images/raw.xz" XZ 0 Off "$backup_work"
        "$backup_dir/image" fsarchiver "$source" "$images/ext4.fsa" None 1 Off "$backup_work" >"$backup_work/fsarchiver.log" 2>&1 || {
            cat "$backup_work/fsarchiver.log" >&2
            exit 1
        }
        grep -E '^Final compression ratio .* [0-9]+\.[0-9]{2}%$' "$backup_work/fsarchiver.log"
    else
        dd if="$source" bs=4M status=none | jetcat-mod 196608 2>/tmp/raw-progress |
            zstd -q -o "$images/raw.zst"
        [[ $(tail -n1 /tmp/raw-progress) == 100 ]]
        fsarchiver -j2 savefs "$images/ext4.fsa" "$source"
    fi
    zstd -q -dc "$images/raw.zst" | cmp - "$source"
    partclone.extfs -c -s "$source" -o "$images/partclone.ext4" -L /tmp/partclone-ext4.log

    if command -v mkfs.ntfs >/dev/null; then
        mkfs.ntfs -F -Q "$source"
    else
        dd if=/dev/vdd of="$source" bs=4M status=none
    fi
    ntfs-3g "$source" "$mounted"
    cp "$fixture" "$mounted/fixture"
    umount "$mounted"
    if [[ "$mode" == roundtrip ]]; then
        "$backup_dir/image" ntfs "$source" "$images/ntfs.xz" XZ 0 Off "$backup_work"
    else
        ntfsclone --save-image --output "$images/ntfs.img" "$source"
    fi

    mkdir -p /tmp/btrfs-fixture
    cp "$fixture" /tmp/btrfs-fixture/fixture
    mkfs.btrfs -f -r /tmp/btrfs-fixture "$source"
    if [[ "$mode" == roundtrip ]]; then
        "$backup_dir/image" btrfs "$source" "$images/partclone.btrfs.zst" Zstd 3 Off "$backup_work"
        "$backup_dir/image" btrfs "$source" "$images/partclone.btrfs.xz" XZ 0 Off "$backup_work"
        rm -rf -- "$backup_work"
    else
        partclone.btrfs -c -s "$source" -o "$images/partclone.btrfs" -L /tmp/partclone-btrfs.log
    fi
fi

if [[ "$mode" != generate ]]; then
    if [[ "$mode" == roundtrip ]]; then
        printf 'Test restore target\n' >/tmp/restore-sentinel
        dd if=/tmp/restore-sentinel of="$target" status=none
        gzip -c "$fixture" >"$images/legacy.gz"
        printf '\211LZO\000' >"$images/legacy-lzo.00"
        printf '\015\012\032\012' >"$images/legacy-lzo.01"
        if restore_test_image raw "$target" None cat "$images/legacy.gz" ||
            restore_test_image raw "$target" None cat "$images/legacy-lzo".*; then
            printf '%s\n' 'Restore accepted a legacy compression format' >&2
            exit 1
        fi
        head -c "$(stat -c %s /tmp/restore-sentinel)" "$target" | cmp /tmp/restore-sentinel -
        restore_test_image raw "$target" XZ cat "$images/raw.xz"
        zstd -q -dc "$images/raw.zst" | cmp - "$target"
        restore_test_image raw "$target" Zstd cat "$images/raw.zst"
    else
        zstd -q -dc "$images/raw.zst" | jetcat-mod 196608 2>/tmp/raw-progress |
            dd of="$target" bs=4M conv=fsync status=none
    fi
    zstd -q -dc "$images/raw.zst" | cmp - "$target"
    verify_filesystem ext4
    echo DISKBACK_TEST_RAW_OK

    partclone.extfs -r -s "$images/partclone.ext4" -O "$target" -L /tmp/partclone-ext4.log
    verify_filesystem ext4
    if [[ "$mode" == roundtrip ]]; then
        zstd -dc "$images/partclone.btrfs.zst" |
            partclone.btrfs -r -s - -O "$target" -L /tmp/partclone-btrfs.log
    else
        partclone.btrfs -r -s "$images/partclone.btrfs" -O "$target" -L /tmp/partclone-btrfs.log
    fi
    btrfs check --readonly "$target"
    mkdir -p /tmp/btrfs-restored
    btrfs restore "$target" /tmp/btrfs-restored
    cmp "$fixture" /tmp/btrfs-restored/fixture
    if [[ "$mode" == roundtrip ]]; then
        restore_test_btrfs_image partclone.btrfs.xz
        btrfs check --readonly "$target"
        mkdir -p /tmp/btrfs-xz-restored
        btrfs restore "$target" /tmp/btrfs-xz-restored
        cmp "$fixture" /tmp/btrfs-xz-restored/fixture
    fi
    echo DISKBACK_TEST_PARTCLONE_OK

    if [[ "$mode" == roundtrip ]]; then
        restore_test_image ntfs "$target" XZ cat "$images/ntfs.xz"
    else
        ntfsclone --restore-image --overwrite "$target" "$images/ntfs.img"
    fi
    verify_filesystem ntfs
    echo DISKBACK_TEST_NTFS_OK

    fsarchiver -j2 restfs "$images/ext4.fsa" "id=0,dest=$target"
    verify_filesystem ext4
    echo DISKBACK_TEST_FSARCHIVER_OK
fi
umount "$images"

if grep -qw diskback.test_network /proc/cmdline; then
    ip link set eth0 up
    udhcpc -q -n -t 4 -i eth0 -s "$dbak_lib/udhcpc.sh"
    ip -4 addr show dev eth0 | grep -F '10.0.2.15/'
    ip addr flush dev eth0
    ip addr add 10.0.2.20/24 dev eth0
    ping -c 1 -W 3 10.0.2.2
    echo DISKBACK_TEST_NETWORK_OK
fi

sync
echo DISKBACK_TEST_COMPLETE
poweroff -f
