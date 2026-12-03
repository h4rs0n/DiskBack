# SPDX-License-Identifier: GPL-2.0-or-later

d_localmenu()
{
  local title location menu_height=17
  local -a time_option=()
  if [ "$image_mount" = /mnt/local ]; then
    title="LOCAL BACKUP / RESTORE"
    location="Local disk partition"
  else
    title="NETWORK SHARE BACKUP / RESTORE"
    location="CIFS (SMB), SSHFS or NFS"
    menu_height=18
    time_option=("T: Display Time" "result after transfer..")
  fi
  $DIALOG --clear --backtitle "$backtitle" \
  --title "$title" \
  --menu "Choose the image location and filename before backing up or restoring." 0 78 "$menu_height" \
  "A: Pick Image Location" "$location ($localdrive)" \
  "B: Config filename"  "Set Image filename ($localimagename)" \
  "C: Toggle split"  "Activate file splitting ($localsplit)" \
  "D: Compression"  "Select compression types ($localzip)" \
  "K: Compression Option" "$(f_compression_summary "$localzip" "${image_levels[$localzip]-}" "Available for Zstd and XZ")" \
  "L: Compression Benchmark" "Measure CPU compression performance" \
  "E: Backup"  "Back up a drive or partition to an image file" \
  "F: Restore"  "Restore a drive or partition from an image file" \
  "G: fsarchiver Backup"  "Back up a partition with fsarchiver" \
  "H: fsarchiver Restore" "Restore a partition with fsarchiver" \
  "I: Btrfs Backup"  "Back up a Btrfs partition with Partclone" \
  "J: Btrfs Restore" "Restore a Btrfs partition with Partclone" \
  "M: MBR" "MBR Backup and Physical Partition Table" \
  "N: NTFSCLONE Backup"  "Back up an NTFS partition with ntfsclone" \
  "O: NTFSCLONE Restore" "Restore an NTFS partition with ntfsclone" \
  "P: Set Image Path" "Choose a subdirectory for the image ($localpath)" \
  "S: Special Commands" "example: route, ping, busybox, etc.." \
  "${time_option[@]}" 2> "$tempfilelocalmenu"
}

# Read the mount table so checking a share does not access the remote server.
f_image_mount_source()
{
  awk -v target="$image_mount" '
    $2 == target { source = $1; type = $3 }
    END { if (source != "") print source, type }
  ' /proc/mounts
}

f_require_image_mount()
{
  if [ -n "$image_mount_source" ] && [ "$image_mount_source" = "$(f_image_mount_source)" ]; then
    return 0
  fi
  f_msgbox "IMAGE LOCATION REQUIRED" "Use A: Pick Image Location to mount the drive or share."
  return 1
}

f_prepare_image_mount()
{
  if [ -n "$(f_image_mount_source)" ] && ! umount "$image_mount" >"$tempfilemountlog" 2>&1; then
    f_textbox "COULD NOT UNMOUNT IMAGE LOCATION" "$tempfilemountlog"
    return 1
  fi
  image_mount_source=
  localdrive=
  localpath=/
  localimagename=
}

d_pick_disk_mount()
{
  local partition disk model index
  local -a choices
  part_info
  read -r -a choices <<< "$partonly"
  for ((index = 0; index < ${#choices[@]}; index += 3)); do
    partition=${choices[index]}
    [ -f "/sys/class/block/$partition/partition" ] || continue
    disk=$(lsblk -ndo PKNAME "/dev/$partition" 2>/dev/null)
    [ -n "$disk" ] || continue
    read -r model <<< "$(lsblk -ndo MODEL "/dev/$disk" 2>/dev/null)"
    choices[index+1]="[$disk${model:+ $model}] ${choices[index+1]}"
  done
  $DIALOG --backtitle "$backtitle" --colors --title "PICK DRIVE" \
    --radiolist "Choose the partition for the image file.\n\Z1(Use Space Bar to select)\Zn" 0 0 0 \
    "${choices[@]}" 2> "$tempfilelocaldrive" || return
  partition=$(cat "$tempfilelocaldrive")
  if [ ! -b "/dev/$partition" ]; then
    f_msgbox "NO PARTITION SELECTED" "Select a local partition with Space Bar."
    return
  fi
  f_prepare_image_mount || return
  if ! mount "/dev/$partition" "$image_mount" >"$tempfilemountlog" 2>&1; then
    f_textbox "COULD NOT MOUNT LOCAL PARTITION" "$tempfilemountlog"
    return
  fi
  image_mount_source=$(f_image_mount_source)
  localdrive=$partition
}

d_pick_network_mount()
{
  local protocol example mounted_source
  local -a mount_command
  $DIALOG --clear --backtitle "$backtitle" --title "NETWORK SHARE" \
    --menu "Choose a protocol for the image directory:" 0 0 0 \
    cifs "CIFS (SMB / Windows share)" \
    sshfs "SSHFS" \
    nfs "NFS" 2> "$tempfilelocalmount" || return
  protocol=$(cat "$tempfilelocalmount")
  case $protocol in
    cifs) example="mount -t cifs //server/share $image_mount -o username=user";;
    sshfs) example="sshfs user@server:directory $image_mount";;
    nfs) example="mount -t nfs -o nolock server:/directory $image_mount";;
    *) return;;
  esac
  f_inputbox "MOUNT NETWORK SHARE" "Enter a mount command for $image_mount.\n\nExample:\n$example" \
    2> "$tempfileip" || return
  read -r -a mount_command < "$tempfileip"
  [ "${#mount_command[@]}" -gt 0 ] || return
  f_prepare_image_mount || return
  clear
  if ! "${mount_command[@]}"; then
    f_msgbox "COULD NOT MOUNT NETWORK SHARE" "Check the mount command, network settings and server."
    return
  fi
  mounted_source=$(f_image_mount_source)
  case "$protocol:${mounted_source##* }" in
    cifs:cifs|cifs:smb3|sshfs:fuse.sshfs|nfs:nfs|nfs:nfs4)
      image_mount_source=$mounted_source
      localdrive=$protocol;;
    *)
      f_msgbox "NETWORK SHARE NOT MOUNTED" "Mount the selected type of share at $image_mount.";;
  esac
}

f_chk_value_local()
{
  f_require_image_mount || return 1
  if [ "$localsplit" = "" ] ; then
    f_msgbox "WARNING" "Splitting not defined, using default\nSplitting: Off"
    localsplit=Off
  fi
  if [ "$localzip" = "" ] ; then
    f_msgbox "WARNING" "Compression not defined, using default\nCompression: None"
    localzip=None
  fi
  if [[ -z $localimagename ]]; then
    localimagename=${1:-$(f_default_image_name "$localzip")}
    f_msgbox "WARNING" "No filename for image set, using default\nFilename: $localimagename"
  fi
  return 0
}

f_check_image_signature()
{
  case $1 in
    1f8b08*|894c5a4f000d0a1a0a)
      printf '%s\n' "This image uses GZip or LZO compression. Select a Zstd, XZ or uncompressed image." >&2
      return 2;;
  esac
}

f_image_decoder()
{
  local -n command_args=$2
  case $1 in
    None) command_args=(cat);;
    Zstd) command_args=(zstd -dc);;
    XZ) command_args=(xz --format=xz -dc);;
    *) printf 'Unsupported restore compression: %s\n' "$1" >&2; return 2;;
  esac
}

f_restore_image_stream()
(
  set -o pipefail
  local compression=$1 header signature
  local -a decoder
  shift
  f_image_decoder "$compression" decoder || return
  header=$(mktemp /tmp/dbak-image-header.XXXXXXXX) || return
  trap 'rm -f -- "$header"' EXIT
  # Keep the prefix binary and check it before opening the restore target.
  dd bs=1 count=9 status=none of="$header" || return
  if [[ ! -s $header ]]; then
    printf '%s\n' "The source image is empty." >&2
    return 2
  fi
  signature=$(hexdump -v -e '1/1 "%02x"' "$header") || return
  f_check_image_signature "$signature" || return
  if [[ $signature == fd377a585a00* && $compression != XZ ]]; then
    printf '%s\n' "This image uses XZ compression. Select XZ in the Compression menu." >&2
    return 2
  elif [[ $compression == XZ && $signature != fd377a585a00* ]]; then
    printf '%s\n' "The source image does not have an XZ header. Check the compression setting." >&2
    return 2
  fi
  cat -- "$header" - | "${decoder[@]}" | "$@"
)

f_write_raw_image()
{
  jetcat-mod "$2" 2>"$3" | dd bs=4M "of=$1" status=none
}

f_run_image_restore()
{
  local type=$1 target=$2 compression=$3 workdir worker writesize status=0
  local -a writer
  shift 3
  if [[ ! -b $target || ! -w $target ]]; then
    f_msgbox "RESTORE TARGET UNAVAILABLE" "Select an available block device."
    return 1
  fi
  if ! workdir=$(mktemp -d /tmp/dbak-restore.XXXXXXXX); then
    f_msgbox "RESTORE FAILED" "Could not create the restore working directory."
    return 1
  fi
  date >/tmp/time
  if [[ $type == raw ]]; then
    writesize=$(getsize "${target#/dev/}")
    writer=(f_write_raw_image "$target" "$writesize" "$workdir/progress")
    (set -o pipefail; "$@" | f_restore_image_stream "$compression" "${writer[@]}") 2>"$workdir/error" &
    worker=$!
    f_image_transfer_progress "$worker" "$workdir" "Restoring the selected drive..." || :
    wait "$worker" || status=$?
  else
    writer=(ntfsclone -r --overwrite "$target" -)
    (set -o pipefail; "$@" | f_restore_image_stream "$compression" "${writer[@]}") 2>"$workdir/error" || status=$?
  fi
  date >>/tmp/time
  if [[ -s $workdir/progress ]]; then
    tail -n5 "$workdir/progress" >>/tmp/time
  fi
  if (( status != 0 )); then
    f_textbox "RESTORE FAILED (exit $status)" "$workdir/error"
  fi
  rm -rf -- "$workdir"
  return "$status"
}

f_restore_local_image()
{
  local type=$1 target=$2 image="$image_mount$localpath$localimagename"
  local -a images=("$image")
  if [[ $localsplit == On ]]; then
    images=("$image".*)
  fi
  f_require_image_mount || return
  f_run_image_restore "$type" "$target" "$localzip" cat -- "${images[@]}"
}

f_restore_btrfs()
{
  f_require_image_mount || return
  local image="$image_mount$localpath${localimagename:-$(f_default_image_name "$localzip")}"
  local signature compression image_info target mounts format_error
  local -a decoder
  if [ ! -f "$image" ] || [ ! -s "$image" ] || [ ! -r "$image" ]; then
    f_msgbox "BTRFS IMAGE NOT FOUND" "Select a readable Btrfs image with B: Config filename.\n\n$image"
    return
  fi

  # The filename and the current compression menu setting may differ from the image format.
  signature=$(hexdump -v -n 9 -e '1/1 "%02x"' "$image") || return
  if ! format_error=$(f_check_image_signature "$signature" 2>&1); then
    f_msgbox "UNSUPPORTED IMAGE COMPRESSION" "$format_error"
    return
  fi
  case $signature in
    70617274636c6f6e65) compression=None;;
    28b52ffd*) compression=Zstd;;
    fd377a585a00*) compression=XZ;;
    *)
      f_msgbox "INVALID BTRFS IMAGE" "This file has an unrecognized Partclone image format.\n\n$image"
      return;;
  esac
  f_image_decoder "$compression" decoder || return

  # partclone.info closes the pipe after reading the header.
  if ! image_info=$(
    set +o pipefail
    "${decoder[@]}" "$image" 2>/dev/null | partclone.info -s - -L "$tempfilebtrfslog" 2>&1
  ) ||
    ! grep -Eiq '^File system:[[:space:]]*BTRFS[[:space:]]*$' <<< "$image_info"; then
    f_msgbox "INVALID BTRFS IMAGE" "Could not read a Btrfs Partclone image header.\n\n$image"
    return
  fi

  f_radiolist "BTRFS RESTORE" "Choose the target device.\n\Z1\Zr\Zb(Use Space Bar)\Zn" \
    "$partlist" 2> "$tempfilelocalrest" || return
  target=/dev/$(cat "$tempfilelocalrest")
  if [ ! -b "$target" ]; then
    f_msgbox "NO TARGET DEVICE" "Select a target block device with Space Bar."
    return
  fi
  $DIALOG --backtitle "$backtitle" --title "ABOUT TO RESTORE BTRFS" --clear --defaultno \
    --yesno "Image: $image\nCompression: $compression\nTarget: $target\n\nAll data on $target will be overwritten. Continue?" 0 0 || return

  f_require_image_mount || return
  if ! mounts=$(lsblk -nro MOUNTPOINTS "$target" 2>/dev/null) || [[ "$mounts" =~ [^[:space:]] ]]; then
    f_msgbox "TARGET IN USE OR UNAVAILABLE" "Select an available device. Unmount $target and any mounted partitions before retrying."
    return
  fi

  clear
  date >/tmp/time
  if (set -o pipefail; "${decoder[@]}" "$image" | partclone.btrfs -r -s - -O "$target" -L "$tempfilebtrfslog"); then
    date >>/tmp/time
    f_msgbox "BTRFS RESTORE COMPLETE" "Restored the image to $target."
    restartcheck
  else
    date >>/tmp/time
    f_textbox "BTRFS RESTORE FAILED" "$tempfilebtrfslog"
  fi
}

f_image_menu()
{
  local files filelist i extx ii retvallocalname retvallocalsplit
  local retvallocalrest choicelocalrest rest fsarchiver msg menu_choice level
  local restore_type restore_choices restore_prompt archive signature format_error
  local image_mount=$1
  local image_mount_source= localdrive= localimagename= localpath=/ localsplit=Off localzip=Zstd
  local -n image_levels=local_compression_levels
  if [ "$image_mount" = /mnt/network ]; then
    local -n image_levels=net_compression_levels
  fi
  mkdir -p "$image_mount" || return
  while d_localmenu
  do
    menu_choice=$(<"$tempfilelocalmenu")
    level=${image_levels[$localzip]-}
    case $menu_choice in
    "A: Pick Image Location")
    if [ "$image_mount" = /mnt/local ]; then
      d_pick_disk_mount
    else
      d_pick_network_mount
    fi;;
    "M: MBR")
    f_chk_value_local image.zst && f_mbr "LOCAL" "$image_mount";;
    "T: Display Time")
    f_textbox "TIME RESULTS" /tmp/time;;
### Modified to give list of image files
    "B: Config filename")
    f_require_image_mount || continue
    files=$(ls -1 -p "$image_mount$localpath" | grep -v /)
    filelist="$(echo Enter Filename on)"
    for i in $files
    do
      extx=$(echo ${i##*.})
      if [ "$extx" = "00" ] ; then
        ii=${i%\.*}
        filelist="$filelist $(echo $ii file off)"
      fi
      filelist="$filelist $(echo $i file off)"
    done
    f_radiolist "BACKUP" "Choose Enter for New File Name\n\Z1\Zr\Zb(Use Space Bar)\Zn\n or Select from following files:" "$filelist" 2> $tempfilelocalname
    retvallocalname=$?
    localimagename=$(cat $tempfilelocalname)
    if [ "$localimagename" = "Enter" ] ; then
      f_inputbox "CONFIG FILENAME" "Enter filename of the stored image. \
\nExample: $(f_default_image_name "$localzip")\n\nFilename:" 2> $tempfilelocalname
      retvallocalname=$?
      case $retvallocalname in
        $DIALOG_OK)
        localimagename=$(cat $tempfilelocalname);;
        $DIALOG_ESC)
        if test -s $tempfilelocalname ; then
          localimagename=$(cat $tempfilelocalname)
        fi;;
      esac
    fi;;
## 11/25/2010 local path
    "P: Set Image Path")
    f_require_image_mount || continue
    files=$(ls -1 -p "$image_mount$localpath" | grep /)
    filelist="$(echo / Path on)"
    for i in $files
    do
      filelist="$filelist $(echo $i file off)"
    done
    f_radiolist "BACKUP" "Choose / for Current Path Name\Z1\Zr\Zb(Use Space Bar)\Zn\n or Select from following files:" "$filelist" 2> $tempfilelocalpath
    localpath=/$(cat $tempfilelocalpath)
    if [ "$localpath" = "//" ] ; then
      localpath="/"
    fi;;
## 11/25/2010 local path
    "C: Toggle split")
    $DIALOG --backtitle "$backtitle" \
    --title "TOGGLE SPLIT" --colors \
    --radiolist "Choose if the imagefile should be split.\n\Z1\Zr\Zb(Use Space Bar)\Zn\
\nIf the FS limits filesize to 2GB, enable splitting!" 0 0 0 \
    "Off" "Splitting off." ON \
    "On" "Splitting on." off  2> $tempfilelocalsplit
    retvallocalsplit=$?
    localsplit=$(cat $tempfilelocalsplit)
    case $retvallocalsplit in
      $DIALOG_OK)
      localsplit=$(cat $tempfilelocalsplit);;
      $DIALOG_ESC)
      if test -s $tempfilelocalsplit ; then
        localsplit=$(cat $tempfilelocalsplit)
      fi;;
    esac;;
    "D: Compression")
      f_pick_compression localzip "$tempfilelocalzip";;
    "K: Compression Option")
      f_set_compression_level "$localzip" image_levels "$tempfilelocalzip";;
    "L: Compression Benchmark")
      f_test_compression "$localzip" "$level";;
    "E: Backup")
      f_chk_value_local &&
        f_backup_image raw "$image_mount$localpath$localimagename" "$localzip" "$level" "$localsplit";;
    "G: fsarchiver Backup")
      f_chk_value_local image.zst &&
        f_backup_image fsarchiver "$image_mount$localpath$localimagename" "$localzip" "$level" "$localsplit";;
    "H: fsarchiver Restore")
    f_chk_value_local image.zst || continue
    archive="$image_mount$localpath$localimagename"
    if ! signature=$(hexdump -v -n 9 -e '1/1 "%02x"' "$archive"); then
      f_msgbox "IMAGE UNAVAILABLE" "Select a readable fsarchiver image."
      continue
    fi
    if ! format_error=$(f_check_image_signature "$signature" 2>&1); then
      f_msgbox "UNSUPPORTED IMAGE COMPRESSION" "$format_error"
      continue
    fi
    f_radiolist "RESTORE" "Choose partition to restore the image to\n\Z1\Zr\Zb(Use Space Bar)\Zn\n\nSelect from:" "$partlist" 2> $tempfilelocalrest
    retvallocalrest=$?
    choicelocalrest=$(cat $tempfilelocalrest)
    if [ "$choicelocalrest" = "" ] ; then
      f_msgbox "ERROR" "No DISK or Partition Selected\nMust use SpaceBar to select Disk/Partition\n->Back to Main Menu."
      continue
    fi
    case $retvallocalrest in
      $DIALOG_OK)
      rest=/dev/$choicelocalrest
      f_yesno "ABOUT TO RESTORE" "Collected information:\
\nSource imagename: $localimagename\
\nTarget disk: $rest\
\n\nAre you sure?"
      case $? in
        $DIALOG_OK)
## msg for the restore options
        msg="$projectname is restoring your drive.\n"
        date >/tmp/time
### 07/21/2007
        f_radiolist "fsarchiver" "Select Version of Fsarchiver to use\n\Z1\Zb(Use Space Bar)\Zn\
\n" "fsarchiver released on fsarchiver released off" 2> /tmp/fsarchiver
        fsarchiver=$(cat /tmp/fsarchiver)
        f_require_image_mount || continue
        if ! "$fsarchiver" restfs -v "$archive" "id=0,dest=$rest"; then
          f_msgbox "RESTORE FAILED" "fsarchiver could not restore the selected image."
          continue
        fi
        date >>/tmp/time
        sleep 10
        rm -f /tmp/out
        touch /tmp/out
        restartcheck;;
      esac;;
    esac;;
    "I: Btrfs Backup")
      f_chk_value_local &&
        f_backup_image btrfs "$image_mount$localpath$localimagename" "$localzip" "$level" "$localsplit";;
    "J: Btrfs Restore")
    f_restore_btrfs;;
    "N: NTFSCLONE Backup")
      f_chk_value_local &&
        f_backup_image ntfs "$image_mount$localpath$localimagename" "$localzip" "$level" "$localsplit";;
    "S: Special Commands")
    f_specialopt;;
    "F: Restore"|"O: NTFSCLONE Restore")
    f_chk_value_local || continue
    if [[ $menu_choice == "O: NTFSCLONE Restore" ]]; then
      restore_type=ntfs
      restore_choices=$partonly
      restore_prompt="Choose NTFS partition to restore the image to"
    else
      restore_type=raw
      restore_choices=$partlist
      restore_prompt="Choose Drive or Partition to restore"
    fi
    f_radiolist "RESTORE" "$restore_prompt\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" \
      "$restore_choices" 2>"$tempfilelocalrest" || continue
    choicelocalrest=$(<"$tempfilelocalrest")
    if [[ -z $choicelocalrest ]]; then
      f_msgbox "ERROR" "Select a disk or partition with Space Bar."
      continue
    fi
    rest=/dev/$choicelocalrest
    f_yesno "ABOUT TO RESTORE" \
      "Image: $image_mount$localpath$localimagename\nSplitting: $localsplit\nCompression: $localzip\nTarget: $rest\n\nAre you sure?" || continue
    f_restore_local_image "$restore_type" "$rest" || continue
    if [[ $restore_type == ntfs ]]; then sleep 10; fi
    restartcheck;;
    esac
  done
}
