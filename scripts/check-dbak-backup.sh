#!/bin/bash
set -euo pipefail

backup_dir=$1
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
mkdir "$work/bin" "$work/job"
cc -std=c11 -O2 -Wall -Wextra -Werror -DJETCAT_BUFFER=1048576 \
    "$2/jetcat-mod.c" -o "$work/bin/jetcat-mod-1M"
export DBAK_TEST_WORK=$work
DBAK_TEST_DD=$(command -v dd)
DBAK_TEST_ZSTD=$(command -v zstd)
DBAK_TEST_SPLIT=$(command -v split)
export DBAK_TEST_DD DBAK_TEST_ZSTD DBAK_TEST_SPLIT

cat >"$work/bin/dd" <<'EOF'
#!/bin/bash
if [[ ${DBAK_TEST_READ_FAIL:-0} == 1 ]]; then exit 41; fi
exec "$DBAK_TEST_DD" "$@"
EOF
cat >"$work/bin/zstd" <<'EOF'
#!/bin/bash
if [[ ${DBAK_TEST_COMPRESS_FAIL:-0} == 1 ]]; then
    cat >/dev/null
    exit 42
fi
exec "$DBAK_TEST_ZSTD" "$@"
EOF
cat >"$work/bin/split" <<'EOF'
#!/bin/bash
[[ $# == 5 && $1 == -d && $2 == -b && $3 == 1000m && $4 == - ]] || exit 43
exec "$DBAK_TEST_SPLIT" -d -b 8 - "$5"
EOF
cat >"$work/bin/ntfsclone" <<'EOF'
#!/bin/bash
[[ $# == 4 && $1 == -s && $2 == -o && $3 == - ]] || exit 44
exec cat -- "$4"
EOF
cat >"$work/bin/ncftpput" <<'EOF'
#!/bin/bash
printf '%s\0' "$@" >"$DBAK_TEST_WORK/ftp.args"
cat >"$DBAK_TEST_WORK/ftp.output" || exit
exit "${DBAK_TEST_FTP_STATUS:-0}"
EOF
cat >"$work/bin/ncftpget" <<'EOF'
#!/bin/bash
printf '%s\0' "$@" >"$DBAK_TEST_WORK/ftp.get.args"
cat "$DBAK_TEST_WORK/ftp.input"
EOF
cat >"$work/bin/udp-sender" <<'EOF'
#!/bin/bash
printf '%s\0' "$@" >"$DBAK_TEST_WORK/udp.args"
if [[ ${@: -2:1} == -f ]]; then
    cat -- "${@: -1}" >"$DBAK_TEST_WORK/udp.output" || exit
else
    cat >"$DBAK_TEST_WORK/udp.output" || exit
fi
exit "${DBAK_TEST_UDP_STATUS:-0}"
EOF
chmod +x "$work"/bin/*
export PATH="$work/bin:$PATH"

expect_status()
{
    local expected=$1 actual=0
    shift
    "$@" >"$work/stdout" 2>"$work/stderr" || actual=$?
    if (( actual != expected )); then
        printf 'Expected exit %s, got %s from %s\n' "$expected" "$actual" "$*" >&2
        cat "$work/stderr" >&2
        return 1
    fi
}

source_image="$work/source with spaces"
printf 'diskBack backup test\n' >"$source_image"
job=$work/job

check_stream_counts()
{
    local output_bytes=$1
    [[ $(<"$job/input-bytes") == "$(stat -c %s -- "$source_image")" ]]
    [[ $(<"$job/output-bytes") == "$output_bytes" ]]
}

"$backup_dir/image" raw "$source_image" "$work/split image" None 3 On "$job"
cat "$work/split image".{00,01,02} | cmp "$source_image" -
[[ ! -e $job/input-bytes && ! -e $job/output-bytes ]]
expect_status 41 env DBAK_TEST_READ_FAIL=1 "$backup_dir/image" raw "$source_image" "$work/read failure" None 3 Off "$job"
expect_status 42 env DBAK_TEST_COMPRESS_FAIL=1 "$backup_dir/image" raw "$source_image" "$work/compress failure" Zstd 3 Off "$job"
expect_status 1 "$backup_dir/image" raw "$source_image" /dev/full None 3 Off "$job"

"$backup_dir/ftp" raw "$source_image" backup.test 'images/raw image.zst' Zstd 3 "$job" -- -u 'test user' -p 'test password'
printf '%s\0' -o useHELP_SITE=0 -m -u 'test user' -p 'test password' -c -d "$job/ncftp.log" backup.test 'images/raw image.zst' |
    cmp "$work/ftp.args" -
zstd -dc "$work/ftp.output" | cmp "$source_image" -
check_stream_counts "$(stat -c %s "$work/ftp.output")"
"$backup_dir/ftp" ntfs "$source_image" backup.test images/ntfs None 3 "$job" --
cmp "$source_image" "$work/ftp.output"
expect_status 46 env DBAK_TEST_FTP_STATUS=46 "$backup_dir/ftp" raw "$source_image" backup.test images/raw None 3 "$job" --

(
    source "$backup_dir/menu.sh"
    f_chk_value_net() { :; }
    f_pick_backup_source() { local -n selected=$4; selected=/dev/test; }
    f_compression_summary() { :; }
    f_yesno() { :; }
    f_run_backup() { printf '%s\0' "$@" >"$work/ftp.menu.args"; }
    restartcheck() { :; }

    partlist= tempfilenetback= ipaddress=192.0.2.1 server=backup.test
    ftppath=images netimagename=raw netzip=XZ
    declare -A net_compression_levels=([XZ]=4)
    ftp_auth_input='user:password with : and spaces'
    f_backup_ftp raw
    printf '%s\0' ftp raw /dev/test backup.test images/raw XZ 4 -- -u user -p 'password with : and spaces' |
        cmp "$work/ftp.menu.args" -
    ftp_auth_input='-u user -p password'
    f_backup_ftp raw
    printf '%s\0' ftp raw /dev/test backup.test images/raw XZ 4 -- -u user -p password |
        cmp "$work/ftp.menu.args" -
)

"$backup_dir/udp" "$source_image" eth1 None 3 "$job" -- --max-bitrate 80m
printf '%s\0' --max-bitrate 80m --interface eth1 -f "$source_image" | cmp "$work/udp.args" -
cmp "$source_image" "$work/udp.output"
"$backup_dir/udp" "$source_image" eth1 Zstd 3 "$job" --
printf '%s\0' --interface eth1 | cmp "$work/udp.args" -
zstd -dc "$work/udp.output" | cmp "$source_image" -
check_stream_counts "$(stat -c %s "$work/udp.output")"
expect_status 47 env DBAK_TEST_UDP_STATUS=47 "$backup_dir/udp" "$source_image" eth1 None 3 "$job" --

source "$backup_dir/../workflows/image.sh"
for compression in GZip Lzop; do
    expect_status 2 "$backup_dir/image" raw "$source_image" "$work/unsupported" "$compression" 3 Off "$job"
    [[ ! -e "$work/unsupported" ]]
done
gzip -c "$source_image" >"$work/old gzip"
printf '\211LZO\000\015\012\032\012payload' >"$work/old lzo"
for image in "$work"/old*; do
    for compression in None Zstd XZ; do
        expect_status 2 f_restore_image_stream "$compression" dd "of=$work/unsupported" status=none <"$image"
        [[ ! -e "$work/unsupported" ]]
        grep -Fq 'GZip or LZO compression' "$work/stderr"
    done
done
printf '\000\377short' >"$work/binary"
f_restore_image_stream None cat <"$work/binary" | cmp "$work/binary" -
zstd -c "$source_image" | f_restore_image_stream Zstd cat | cmp "$source_image" -

"$backup_dir/image" raw "$source_image" "$work/xz split" XZ 0 On "$job"
cat "$work/xz split".* | xz -dc | cmp "$source_image" -
cat "$work/xz split".* | f_restore_image_stream XZ cat | cmp "$source_image" -
expect_status 2 "$backup_dir/image" raw "$source_image" "$work/unsupported" XZ 10 Off "$job"
[[ ! -e $work/unsupported ]]
cat "$work/xz split".* >"$work/xz.image"
check_stream_counts "$(stat -c %s "$work/xz.image")"
for compression in None Zstd; do
    expect_status 2 f_restore_image_stream "$compression" dd "of=$work/unsupported" status=none <"$work/xz.image"
    [[ ! -e $work/unsupported ]]
done
expect_status 2 f_restore_image_stream XZ dd "of=$work/unsupported" status=none <"$source_image"
[[ ! -e $work/unsupported ]]
"$backup_dir/ftp" ntfs "$source_image" backup.test images/ntfs.xz XZ 3 "$job" --
xz -dc "$work/ftp.output" | cmp "$source_image" -
check_stream_counts "$(stat -c %s "$work/ftp.output")"
"$backup_dir/udp" "$source_image" eth1 XZ 3 "$job" --
f_restore_image_stream XZ cat <"$work/udp.output" | cmp "$source_image" -
(
    source "$backup_dir/menu.sh"
    source "$backup_dir/../workflows/network.sh"
    ftp_auth_input='user:password with : and spaces'
    ncftpopt='-o useHELP_SITE=0'
    server=backup.test ftppath=images netimagename='raw image.zst'
    zstd -c "$source_image" >"$work/ftp.input"
    f_read_ftp_image | f_restore_image_stream Zstd cat | cmp "$source_image" -
    printf '%s\0' -o useHELP_SITE=0 -u user -p 'password with : and spaces' -c -V "$server" "$ftppath/$netimagename" |
        cmp "$work/ftp.get.args" -
    netimagename='raw image.xz'
    cp "$work/ftp.output" "$work/ftp.input"
    f_read_ftp_image | f_restore_image_stream XZ cat | cmp "$source_image" -
)
echo 'dbak images: split images, FTP, UDPCAST, pipeline failures and legacy format rejection verified'
