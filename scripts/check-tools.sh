#!/bin/bash
set -euo pipefail

work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
src=$1
# Use data longer than both buffers and with a partial final read.
dd if=/dev/urandom of="$work/input" bs=128K count=9 status=none
printf diskBack >> "$work/input"
for buffer in 8192 1048576; do
    cc -std=c11 -O2 -Wall -Wextra -Werror -DJETCAT_BUFFER="$buffer" "$src/jetcat-mod.c" -o "$work/jetcat"
    "$work/jetcat" 1153 < "$work/input" > "$work/output" 2> "$work/progress"
    cmp "$work/input" "$work/output"
    grep -Eq '^100\.00%[[:space:]].*MB of [0-9.]+MB[[:space:]]+time:' "$work/progress"
    [[ $(tail -n1 "$work/progress") == 100 ]]
    if "$work/jetcat" 1153 < "$work/input" > /dev/full 2> "$work/progress"; then
        echo "jetcat reported success after a write failure" >&2
        exit 1
    fi
    [[ $(tail -n1 "$work/progress") == ERROR ]]
done
mkfifo "$work/live-input"
"$work/jetcat" --count-file "$work/count" <"$work/live-input" >"$work/live-output" &
worker=$!
{
    printf 'first'
    for attempt in {1..30}; do
        if [[ -s $work/count && $(<"$work/count") == 5 ]]; then
            touch "$work/count-seen"
            break
        fi
        sleep 0.1
    done
    printf 'second'
} >"$work/live-input"
wait "$worker"
[[ -e $work/count-seen && $(<"$work/count") == 11 && $(<"$work/live-output") == firstsecond ]]
echo 'jetcat: both buffer sizes passed data, progress and write-error checks'
