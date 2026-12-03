#!/bin/bash
set -euo pipefail

# Run as dialog when called by /dbak. Choices are returned on stderr as in dialog.
if [[ ${1-} != --run ]]; then
    title= message=
    arguments=("$@")
    while (( $# > 1 )); do
        case $1 in
            --title) title=$2; shift ;;
            --msgbox) message=$2; break ;;
        esac
        shift
    done
    number=$(<"$DBAK_TEST_WORK/step")
    ((number += 1))
    printf '%s\n' "$number" >"$DBAK_TEST_WORK/step"
    printf '%s\n' "$PPID" >"$DBAK_TEST_WORK/session-pid"
    line=$(sed -n "${number}{p;q;}" "$DBAK_TEST_WORK/dialogs")
    IFS='|' read -r expected status response checks <<<"$line"
    if [[ $title != "$expected" || -z $status ]]; then
        printf 'Step %s expected %q, got %q\n' "$number" "$expected" "$title" >>"$DBAK_TEST_WORK/errors"
        exit 1
    fi
    IFS=';' read -r -a expected_text <<<"$checks"
    for item in "${expected_text[@]}"; do
        if [[ ${arguments[*]} != *"$item"* ]]; then
            printf 'Step %s (%s) missing %q\n' "$number" "$title" "$item" >>"$DBAK_TEST_WORK/errors"
            exit 1
        fi
    done
    if [[ $title == 'COMPRESSION BENCHMARK RESULTS' ]]; then
        printf 'CPU compression benchmark\n%b\n' "$message"
    fi
    if [[ $title == 'COMPRESSION' && ( " ${arguments[*]} " == *" GZip "* || " ${arguments[*]} " == *" Lzop "* ) ]]; then
        printf '%s\n' 'The compression menu offered a legacy format' >>"$DBAK_TEST_WORK/errors"
        exit 1
    fi
    if [[ -n $response ]]; then printf '%s\n' "$response" >&2; fi
    exit "$status"
fi

dbak_lib=/usr/lib/diskback
bash -n /dbak
[[ $(readlink /bin/dbak) == ../dbak ]]
for module in "$dbak_lib"/{session,ui,devices}.sh "$dbak_lib"/workflows/*.sh "$dbak_lib"/backup/*.sh; do
    bash -n "$module"
    bash -T -c '
        trap '\''[[ $BASH_COMMAND == source\ * ]] || {
            printf "Unexpected command while sourcing %s: %s\n" "$1" "$BASH_COMMAND" >&2
            exit 1
        }'\'' DEBUG
        source "$1"
    ' bash "$module"
done

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export DBAK_TEST_WORK=$work
mkdir "$work/bin"
printf '0\n' >"$work/step"
cat >"$work/bin/ifconfig" <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$DBAK_TEST_WORK/ifconfig"
[[ $* == 'lo 192.0.2.5 up' ]]
EOF
cat >"$work/bin/ip" <<'EOF'
#!/bin/bash
[[ $* == '-4 addr show dev lo' ]] || exit 1
if [[ -s $DBAK_TEST_WORK/ifconfig ]]; then
    printf '    inet 192.0.2.5/24 scope global lo\n'
fi
EOF
chmod +x "$work/bin/ifconfig" "$work/bin/ip"

# Record the exact backup compressor arguments, then run the ISO's compressors.
cat >"$work/bin/zstd" <<'EOF'
#!/bin/bash
printf 'zstd %s\n' "$*" >>"$DBAK_TEST_WORK/compressors"
if [[ $(grep -c '^zstd -5 ' "$DBAK_TEST_WORK/compressors") == 4 ]]; then
    printf 'Simulated compressor error\n' >&2
    exit 42
fi
exec /usr/bin/zstd "$@"
EOF
chmod +x "$work/bin/zstd"

cat >"$work/dialogs" <<'EOF'
INFORMATION|0||YES to proceed, NO to quit.
MAIN MENU|0|Network Backup / Restore|
NETWORK BACKUP / RESTORE|0|G: Compression|Ethernet device (lo;Static IPv4 or DHCP (192.0.2.5);FTP server IP or hostname (192.0.2.1);useridpass (-u workflow -p fixture);filename on FTP (sample.zst);Default directory (test-images);compression types (Zstd)
COMPRESSION|0|Zstd|
NETWORK BACKUP / RESTORE|0|K: Compression Option|Zstd level 3
ZSTD COMPRESSION LEVEL|0|12|--default-item 3
NETWORK BACKUP / RESTORE|0|L: Compression Benchmark|Zstd level 12
COMPRESSION BENCHMARK|0||--yesno;Zstd level 12;256 MiB;Runs: 3
COMPRESSION BENCHMARK RUNNING|0||
COMPRESSION BENCHMARK RESULTS|0||Zstd level 12;Elapsed time:;CPU time (user + system):;Input throughput:;Average CPU usage:;Compressed size:
NETWORK BACKUP / RESTORE|0|C: Network Share|Zstd level 12
NETWORK SHARE BACKUP / RESTORE|0|K: Compression Option|Zstd level 12
ZSTD COMPRESSION LEVEL|0|9|--default-item 12
NETWORK SHARE BACKUP / RESTORE|0|L: Compression Benchmark|Zstd level 9
COMPRESSION BENCHMARK|0||--yesno;Zstd level 9
COMPRESSION BENCHMARK RUNNING|0||
COMPRESSION BENCHMARK RESULTS|0||Zstd level 9;Input throughput:
NETWORK SHARE BACKUP / RESTORE|0|F: Restore|Zstd level 9
IMAGE LOCATION REQUIRED|0||Use A: Pick Image Location
NETWORK SHARE BACKUP / RESTORE|0|D: Compression|Zstd level 9
COMPRESSION|0|XZ|--default-item Zstd
NETWORK SHARE BACKUP / RESTORE|0|K: Compression Option|XZ (LZMA2) level 3
XZ COMPRESSION LEVEL|0|2|--default-item 3
NETWORK SHARE BACKUP / RESTORE|1||XZ (LZMA2) level 2
NETWORK BACKUP / RESTORE|0|G: Compression|Zstd level 9
COMPRESSION|0|XZ|--default-item Zstd
NETWORK BACKUP / RESTORE|0|G: Compression|XZ (LZMA2) level 2
COMPRESSION|0|Zstd|--default-item XZ
NETWORK BACKUP / RESTORE|1||Zstd level 9
MAIN MENU|0|Local Backup / Restore|
LOCAL BACKUP / RESTORE|0|K: Compression Option|Zstd level 3
ZSTD COMPRESSION LEVEL|0|5|--default-item 3
LOCAL BACKUP / RESTORE|0|L: Compression Benchmark|Zstd level 5
COMPRESSION BENCHMARK|255||--yesno;Zstd level 5
LOCAL BACKUP / RESTORE|0|L: Compression Benchmark|Zstd level 5
COMPRESSION BENCHMARK|0||--yesno;Zstd level 5
COMPRESSION BENCHMARK RUNNING|0||
COMPRESSION BENCHMARK RESULTS|0||Zstd level 5;Input throughput:
LOCAL BACKUP / RESTORE|0|L: Compression Benchmark|
COMPRESSION BENCHMARK|0||--yesno;Zstd level 5
COMPRESSION BENCHMARK RUNNING|0||
COMPRESSION BENCHMARK FAILED|0||Zstd level 5;Simulated compressor error
LOCAL BACKUP / RESTORE|0|D: Compression|
COMPRESSION|0|XZ|XZ container with LZMA2 compression
LOCAL BACKUP / RESTORE|0|K: Compression Option|XZ (LZMA2) level 3
XZ COMPRESSION LEVEL|0|0|--default-item 3;Level 0;Level 9
LOCAL BACKUP / RESTORE|0|L: Compression Benchmark|XZ (LZMA2) level 0
COMPRESSION BENCHMARK|255||--yesno;XZ (LZMA2) level 0
LOCAL BACKUP / RESTORE|0|D: Compression|
COMPRESSION|255||--default-item XZ
LOCAL BACKUP / RESTORE|0|D: Compression|XZ (LZMA2) level 0
COMPRESSION|0|None|
LOCAL BACKUP / RESTORE|0|L: Compression Benchmark|
COMPRESSION BENCHMARK|0||--msgbox;Select a compression algorithm
LOCAL BACKUP / RESTORE|1||Select compression types (None)
MAIN MENU|0|Network Backup / Restore|
NETWORK BACKUP / RESTORE|1||Zstd level 9
MAIN MENU|0|Local Backup / Restore|
LOCAL BACKUP / RESTORE|1||Zstd level 5
MAIN MENU|0|Clone Disk|
CLICK'n'CLONE|1||
MAIN MENU|0|Utilities|
UTILITIES|0|J: ddrescue|
DDRESCUE|1||
UTILITIES|1||
MAIN MENU|0|ClearHP|
PICK DRIVE|1||Pick Partition to erase PAGE/HIBERNATION FILE
MAIN MENU|0|Show Help|
HELP|0||/usr/lib/diskback/help
MAIN MENU|0|Reboot / Power Off|
POWER OPTIONS|0|Reboot After Operation|Toggle automatic reboot (No);Toggle automatic shutdown (Yes)
POWER OPTIONS|1||Toggle automatic reboot (Yes);Toggle automatic shutdown (No)
MAIN MENU|1||
EXIT|0||Thanks for using dbak.
EOF

DIALOG=$0 PATH="$work/bin:$PATH" /dbak 192.0.2.1 sample.zst workflow:fixture 192.0.2.5 test-images lo poweroff
if [[ -s $work/errors ]]; then
    cat "$work/errors" >&2
    exit 1
fi
[[ $(<"$work/step") -eq $(wc -l <"$work/dialogs") ]]
[[ $(<"$work/ifconfig") == 'lo 192.0.2.5 up' ]]
cmp "$work/compressors" - <<'EOF'
zstd -12 -c
zstd -12 -c
zstd -12 -c
zstd -9 -c
zstd -9 -c
zstd -9 -c
zstd -5 -c
zstd -5 -c
zstd -5 -c
zstd -5 -c
EOF
if compgen -G '/tmp/dbak-benchmark.*' >/dev/null; then
    printf 'Compression benchmark left temporary files\n' >&2
    exit 1
fi
pid=$(<"$work/session-pid")
if compgen -G "/tmp/test*$pid" >/dev/null; then
    printf 'dbak session %s left menu temporary files\n' "$pid" >&2
    exit 1
fi

echo DISKBACK_TEST_WORKFLOWS_OK
