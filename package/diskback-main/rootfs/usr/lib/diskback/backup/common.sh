# SPDX-License-Identifier: GPL-2.0-or-later

backup_error()
{
    printf '%s\n' "$*" >&2
    return 2
}

backup_check_input()
{
    local source=$1 workdir=$2
    [[ -r $source && ( -b $source || -f $source ) ]] ||
        { backup_error "Cannot read backup source: $source"; return; }
    [[ -d $workdir && -w $workdir ]] ||
        { backup_error "Cannot write backup working directory: $workdir"; return; }
}

backup_compressor()
{
    local format=$1 level=$2
    local -n command_args=$3
    case $format in
        None) command_args=(cat) ;;
        Zstd)
            [[ $level =~ ^([1-9]|1[0-9])$ ]] ||
                { backup_error "Invalid Zstd level: $level"; return; }
            command_args=(zstd "-$level" -c) ;;
        XZ)
            [[ $level =~ ^[0-9]$ ]] ||
                { backup_error "Invalid XZ level: $level"; return; }
            command_args=(xz --format=xz -T0 "-$level" -c) ;;
        *) backup_error "Unknown compression: $format" ;;
    esac
}

backup_read()
{
    local type=$1 source=$2 workdir=$3 count_file=${4-} bytes
    local -a reader size meter=(jetcat-mod-1M)
    if [[ -n $count_file ]]; then
        meter+=(--count-file "$count_file")
    fi
    case $type in
        raw)
            if [[ -b $source ]]; then
                bytes=$(blockdev --getsize64 "$source") || return
            else
                bytes=$(stat -c %s -- "$source") || return
            fi
            reader=(dd "if=$source" bs=4M status=none)
            size=("$((bytes / 1024))")
            ;;
        ntfs) reader=(ntfsclone -s -o - "$source"); size=() ;;
        btrfs) reader=(partclone.btrfs -c -s "$source" -o - -L "$workdir/partclone.log"); size=() ;;
        *) backup_error "Unknown backup type: $type" ;;
    esac
    if [[ $type == raw || -n $count_file ]]; then
        "${reader[@]}" | "${meter[@]}" "${size[@]}" 2>"$workdir/progress"
    else
        "${reader[@]}"
    fi
}

backup_stream()
{
    local type=$1 source=$2 workdir=$3 compression=$4
    shift 4
    if [[ $compression == None ]]; then
        backup_read "$type" "$source" "$workdir"
    else
        backup_read "$type" "$source" "$workdir" "$workdir/input-bytes" |
            "$@" |
            jetcat-mod-1M --count-file "$workdir/output-bytes"
    fi
}
