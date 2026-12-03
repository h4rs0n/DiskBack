#!/bin/bash
set -euo pipefail

root=$1
exports=$2
output=$3
mkdir -p "$output/diskback-sources"
cp "$root/sources.lock" "$exports/manifest.json" "$exports/"*.tar "$output/diskback-sources/"
archive=$(mktemp "$output/diskback-sources/.project.XXXXXXXX")
trap 'rm -f -- "$archive"' EXIT
tar --exclude='./.git' --exclude='./dl' --exclude='./out' --exclude='__pycache__' \
    --mtime="@${SOURCE_DATE_EPOCH:?}" --sort=name --owner=0 --group=0 -C "$root" -cf - . |
    gzip -n > "$archive"
mv -f "$archive" "$output/diskback-sources/diskBack.tar.gz"
