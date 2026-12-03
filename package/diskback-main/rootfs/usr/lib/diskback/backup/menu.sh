# SPDX-License-Identifier: GPL-2.0-or-later

f_backup_ratio()
{
  local workdir=$1 input output
  read -r output 2>/dev/null <"$workdir/output-bytes" || return 1
  read -r input 2>/dev/null <"$workdir/input-bytes" || return 1
  LC_ALL=C awk -v input="$input" -v output="$output" 'BEGIN {
    if (input <= 0 || output <= 0) exit 1
    printf "Compression ratio (output / input): %.2f%%\n", 100 * output / input
  }'
}

f_watch_backup_ratio()
{
  local workdir=$1 ratio last_ratio=
  while [[ -d $workdir ]] && sleep 1; do
    if ratio=$(f_backup_ratio "$workdir") && [[ $ratio != "$last_ratio" ]]; then
      printf '\n%s\n' "$ratio" >&2
      last_ratio=$ratio
    fi
  done
}

f_transfer_gauge_updates()
{
  local worker=$1 workdir=$2 message=$3 show_ratio=${4:-no} line percent ratio=
  local previous_total= previous_idle=
  local cpu_total cpu_idle total_delta idle_delta cpu_usage ram_usage
  while kill -0 "$worker" 2>/dev/null; do
    line=
    if [[ -s $workdir/progress ]]; then
      line=$(tail -n1 "$workdir/progress")
    fi
    percent=0
    if [[ $line =~ ^([0-9]{1,3}) ]]; then
      percent=${BASH_REMATCH[1]}
      # The compressor or writer can still be finishing after the reader reaches 100.
      (( percent < 100 )) || percent=99
    fi
    cpu_usage=--
    read -r cpu_total cpu_idle <<< "$(f_cpu_times < /proc/stat)"
    if [[ -n $cpu_total && -n $previous_total ]]; then
      total_delta=$((cpu_total - previous_total))
      idle_delta=$((cpu_idle - previous_idle))
      if ((total_delta > 0 && idle_delta >= 0 && idle_delta <= total_delta)); then
        cpu_usage="$((100 * (total_delta - idle_delta) / total_delta))%"
      fi
    fi
    previous_total=$cpu_total
    previous_idle=$cpu_idle
    ram_usage=$(f_ram_usage < /proc/meminfo)
    if [[ $show_ratio == yes ]]; then
      ratio=$(f_backup_ratio "$workdir") || ratio='Compression ratio (output / input): --'
      ratio=$'\n\n'$ratio
    fi
    printf 'XXX\n%s\n%s\n\nCPU %s   RAM %s%s\n\n%s\nXXX\n' \
      "$percent" "$message" "$cpu_usage" "${ram_usage:---}" "$ratio" "$line" || return
    sleep 1
  done
  if [[ $show_ratio == yes && -f $workdir/complete ]] && ratio=$(f_backup_ratio "$workdir"); then
    printf 'XXX\n100\nBackup complete.\n\n%s\nXXX\n' "$ratio" && sleep 1
  fi
}

f_image_transfer_progress()
{
  f_transfer_gauge_updates "$@" |
    "$DIALOG" --backtitle "$backtitle" --title "Working..." --clear \
    --gauge "One moment..." 22 75
}

f_run_backup()
{
  local transport=$1 type=$2 source_device=$3
  shift 3
  local workdir worker compression=None show_ratio=no ratio status=0
  local -a command=("$backup_dir/$transport")
  if [[ ! -b $source_device || ! -r $source_device ]]; then
    f_msgbox "BACKUP SOURCE UNAVAILABLE" "Select an available block device."
    return 1
  fi
  if ! workdir=$(mktemp -d /tmp/dbak-backup.XXXXXXXX); then
    f_msgbox "BACKUP FAILED" "Could not create the backup working directory."
    return 1
  fi

  if [[ $transport != udp ]]; then
    command+=("$type")
  fi
  case $transport in
    image|udp) compression=$2;;
    ftp) compression=$3;;
  esac
  if [[ $compression != None && $type != fsarchiver ]]; then
    show_ratio=yes
  fi
  command+=("$source_device")
  # The working directory precedes the optional tool arguments.
  while (( $# )) && [[ $1 != -- ]]; do
    command+=("$1")
    shift
  done
  command+=("$workdir" "$@")

  date >/tmp/time
  if [[ $type == raw ]]; then
    ("${command[@]}" && { : >"$workdir/complete" || :; }) 2>"$workdir/error" &
    worker=$!
    f_image_transfer_progress "$worker" "$workdir" "Backing up the selected drive..." "$show_ratio" || :
    wait "$worker" || status=$?
  elif [[ $show_ratio == yes ]]; then
    f_watch_backup_ratio "$workdir" &
    worker=$!
    "${command[@]}" || status=$?
    kill "$worker" 2>/dev/null || :
    wait "$worker" 2>/dev/null || :
  else
    "${command[@]}" || status=$?
  fi
  date >>/tmp/time
  if [[ -s $workdir/progress ]]; then
    tail -n5 "$workdir/progress" >>/tmp/time
  fi
  if (( status == 0 )) && [[ $show_ratio == yes ]] && ratio=$(f_backup_ratio "$workdir"); then
    printf '%s\n' "$ratio" >>/tmp/time
    if [[ $type != raw ]]; then
      printf '\n%s\n' "$ratio"
    fi
  fi
  if (( status != 0 )); then
    printf 'Backup failed (exit %s).\n' "$status" >>/tmp/time
    if [[ -s $workdir/error ]]; then
      f_textbox "BACKUP FAILED (exit $status)" "$workdir/error"
    elif [[ -s $workdir/partclone.log ]]; then
      f_textbox "BACKUP FAILED (exit $status)" "$workdir/partclone.log"
    else
      f_msgbox "BACKUP FAILED" "The backup command exited with status $status."
    fi
  fi
  rm -rf -- "$workdir"
  return "$status"
}

f_pick_backup_source()
{
  local prompt=$1 choices=$2 selection_file=$3 selection
  local -n result=$4
  f_radiolist "BACKUP" "$prompt\n\\Z1\\Zr\\Zb(Use Space Bar)\\Zn" "$choices" \
    2>"$selection_file" || return
  selection=$(<"$selection_file")
  if [[ -z $selection || ! -b /dev/$selection ]]; then
    f_msgbox "NO BACKUP SOURCE" "Select a disk or partition with Space Bar."
    return 1
  fi
  result=/dev/$selection
}

f_backup_image()
{
  local type=$1 destination=$2 compression=$3 level=$4 split=$5
  local source_device prompt="Choose Partition to backup" choices=$partlist
  local detail
  case $type in
    raw) prompt="Choose Drive or Partition to backup" ;;
    ntfs) prompt="Choose NTFS Partition ONLY to backup"; choices=$partonly ;;
  esac
  f_pick_backup_source "$prompt" "$choices" "$tempfilelocalback" source_device || return
  detail=$(f_compression_summary "$compression" "$level")
  if [[ $type == fsarchiver ]]; then
    f_radiolist "Fsarchiver compression" "Choose Zstd Compression Option" \
      "1 Level-1 on 2 Level-2 off 3 Level-3 off 4 Level-4 off" 2>"$tempfilelocalzip" || return
    level=$(<"$tempfilelocalzip")
    [[ $level =~ ^[1-4]$ ]] || return 1
    detail="Zstd level $level"
  fi
  if [[ $type == raw || $type == ntfs ]]; then
    detail+="\\nSplitting: $split"
  fi
  f_yesno "ABOUT TO BACKUP" \
    "Target image: $destination\\nCompression: $detail\\nSource Drive: $source_device\\n\\nAre you sure?" || return
  if [[ $type == fsarchiver ]]; then
    f_radiolist "fsarchiver" "Select Version of Fsarchiver to use" "fsarchiver released on" \
      2>"$tempfilelocalzip" || return
  fi
  f_require_image_mount || return
  f_run_backup image "$type" "$source_device" "$destination" "$compression" "$level" "$split" || return
  restartcheck
  if [[ $type != raw ]]; then sleep 10; fi
}

f_ftp_auth_args()
{
  local -n auth_args=$1
  auth_args=()
  case $ftp_auth_input in
    '') ;;
    -u[[:blank:]]*) read -r -a auth_args <<< "$ftp_auth_input" ;;
    *:*) auth_args=(-u "${ftp_auth_input%%:*}" -p "${ftp_auth_input#*:}") ;;
    *) auth_args=(-u "$ftp_auth_input") ;;
  esac
}

f_backup_ftp()
{
  local type=$1 source_device prompt choices level
  local -a auth=()
  f_chk_value_net || return
  level=${net_compression_levels[$netzip]-}
  if [[ $type == raw ]]; then
    prompt="Choose Drive or Partition to backup"
    choices=$partlist
  else
    prompt="Choose NTFS Partition ONLY to backup"
    choices=$partonly
  fi
  f_pick_backup_source "$prompt" "$choices" "$tempfilenetback" source_device || return
  f_yesno "ABOUT TO BACKUP" \
    "Local IP Address: $ipaddress\\nFTP server: $server\\nTarget image: $ftppath/$netimagename\\nCompression: $(f_compression_summary "$netzip" "$level")\\nSource Drive: $source_device\\n\\nAre you sure?" || return
  f_ftp_auth_args auth
  f_run_backup ftp "$type" "$source_device" "$server" "$ftppath/$netimagename" \
    "$netzip" "$level" -- "${auth[@]}" || return
  restartcheck
  if [[ $type != raw ]]; then sleep 10; fi
}

f_backup_udp()
{
  local source_device level=${net_compression_levels[$netzip]-}
  local -a options=()
  f_pick_backup_source "Choose Drive or Partition to backup/send" "$partlist" \
    "$tempfilenetback" source_device || return
  f_yesno "ABOUT TO UDP-SEND" \
    "Local IP Address: $ipaddress\\nCompression: $(f_compression_summary "$netzip" "$level")\\nSource Drive: $source_device\\n\\nAre you sure?" || return
  read -r -a options <<< "$1"
  f_run_backup udp "" "$source_device" "$device" "$netzip" "$level" -- "${options[@]}" || return
  echo "10 Second Pause"
  sleep 10
}
