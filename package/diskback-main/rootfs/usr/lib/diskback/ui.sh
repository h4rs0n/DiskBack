# SPDX-License-Identifier: GPL-2.0-or-later

f_textbox()
{
  $DIALOG --clear --backtitle "$backtitle" --title "$1" --textbox $2 0 0
}

f_msgbox()
{
  $DIALOG --backtitle "$backtitle" --colors --title "$1" --clear --msgbox "$2" 0 0
}

f_yesno()
{
  $DIALOG --backtitle "$backtitle" --title "$1" --clear --yesno "$2" 0 0
}

f_inputbox()
{
  $DIALOG --colors --backtitle "$backtitle" --title "$1" --clear --inputbox "$2" 0 0
}

f_radiolist()
{
  $DIALOG --backtitle "$backtitle" --colors --title "$1" --radiolist "$2" 0 0 0 $3
}

f_pick_compression()
{
  local -n current_compression=$1
  local result_file=$2 selected
  local -A states=([None]=off [Zstd]=off [XZ]=off)
  states[$current_compression]=on
  $DIALOG --backtitle "$backtitle" --title "COMPRESSION" --colors \
    --default-item "$current_compression" \
    --radiolist "Choose a compression format. Use Space Bar to select." 0 0 0 \
    None "No compression" "${states[None]}" \
    Zstd "Zstd compression" "${states[Zstd]}" \
    XZ "XZ container with LZMA2 compression" "${states[XZ]}" \
    2>"$result_file" || return
  selected=$(<"$result_file")
  case $selected in
    None|Zstd|XZ) current_compression=$selected;;
  esac
}

f_compression_summary()
{
  case $1 in
    Zstd) printf 'Zstd level %s' "$2";;
    XZ) printf 'XZ (LZMA2) level %s' "$2";;
    *) printf '%s' "${3:-$1}";;
  esac
}

f_default_image_name()
{
  case $1 in
    XZ) printf '%s' image.xz;;
    *) printf '%s' image.zst;;
  esac
}

f_set_compression_level()
{
  local format=$1 result_file=$3 first last level state selected
  local -n levels=$2
  case $format in
    Zstd) first=1; last=19;;
    XZ) first=0; last=9;;
    *) f_msgbox "COMPRESSION OPTION" "Choose Zstd or XZ under Compression to set its level."; return;;
  esac
  local -a choices=()
  for ((level = first; level <= last; level++)); do
    state=off
    [[ $level != "${levels[$format]}" ]] || state=on
    choices+=("$level" "Level $level" "$state")
  done
  $DIALOG --backtitle "$backtitle" --title "${format^^} COMPRESSION LEVEL" \
    --default-item "${levels[$format]}" \
    --radiolist "Choose a $format level from $first (fastest) to $last (highest compression).\nThe default is 3. Use Space Bar to select." 0 60 10 \
    "${choices[@]}" 2> "$result_file" || return
  selected=$(<"$result_file")
  if [[ $selected =~ ^(0|[1-9][0-9]?)$ ]] && (( selected >= first && selected <= last )); then
    levels[$format]=$selected
  fi
}

f_cpu_times()
{
  LC_ALL=C awk '
    $1 == "cpu" {
      if (NF < 9) exit
      for (field = 2; field <= 9; field++) {
        if ($field !~ /^[0-9]+$/) exit
        total += $field
      }
      printf "%.0f %.0f\n", total, $5 + $6
      exit
    }'
}

f_ram_usage()
{
  LC_ALL=C awk '
    BEGIN { available = -1 }
    $1 == "MemTotal:" && $2 ~ /^[0-9]+$/ { total = $2 + 0 }
    $1 == "MemAvailable:" && $2 ~ /^[0-9]+$/ { available = $2 + 0 }
    END {
      if (total > 0 && available >= 0 && available <= total) {
        printf "%.2f GB / %.2f GB\n", (total - available) * 1024 / 1000000000, total * 1024 / 1000000000
      }
    }'
}

progress()
{
  local mode=${1-} previous_total= previous_idle=
  local cpu_total cpu_idle total_delta idle_delta cpu_usage ram_usage
## Added a redirection of stderr from ncftp commands.
## Would get an error message rarely about a register 82 problem with duplex
## mismatch. This error would message the contents of the screen, but the updates
## of the progress would go on. Redirects output to file, and then displays last
## two lines of the file.
## This just sets the starting value as being OK
  echo "OK" >$ncftpstat
  echo "0.00% Starting" > $progout
## Added the Start time of the process to the progress screen
## Removed - Replaced with modification to jetcat-mod to
## Display MBs of data transferred of total, and Elapsed time.
## starttime=$(date +%T)
  (
  while test "$pcnt" != "100"
  do
## changed to a common progress.out file for all progress
    pcnt=$(tail -n1 "$progout")
    if [ "$pcnt" = ERROR ]; then
      break
    fi
    echo "XXX"
## Modified Jetcat-mod to display two decimal positions
## have to cut off the decimals for the gauge to work.
    echo $pcnt | cut -d. -f 1
    printf "\n"
## msg variable set before calling the progress function to
## make minor variation between different screens.
    printf "%s\n" "$msg"
    printf "%s\n" "The progress bar shows the ratio of written source data"
    printf "%s\n" "and size of destination (harddrive/image). It will not be"
    printf "%s\n\n" "accurate if you restore 50G to a 100G drive for example."
    printf "%s\n\n" "Please stand by, this will take some time!"
    if [ -z "$image_mount" ] && [ -n "$device" ]; then
      printf "%s\n\n" "Device $device Speed $speed Duplex $duplex"
    fi
    if [[ "$mode" == backup || "$mode" == restore ]]; then
      cpu_usage=--
      read -r cpu_total cpu_idle <<< "$(f_cpu_times 2>/dev/null < /proc/stat)"
      if [ -n "$cpu_total" ] && [ -n "$previous_total" ]; then
        total_delta=$((cpu_total - previous_total))
        idle_delta=$((cpu_idle - previous_idle))
        if ((total_delta > 0 && idle_delta >= 0 && idle_delta <= total_delta)); then
          cpu_usage="$((100 * (total_delta - idle_delta) / total_delta))%"
        fi
      fi
      previous_total=$cpu_total
      previous_idle=$cpu_idle
      ram_usage=$(f_ram_usage 2>/dev/null < /proc/meminfo)
      printf 'CPU %s   RAM %s\n' "$cpu_usage" "${ram_usage:---}"
    fi
## Percentage displays with 2 decimal places, plus start time and current time.
## This lets one check time status of process in addition to percentage
    printf "%s\n" "Progress"
    printf "%s\n" "$pcnt"
## Removed Current time and Start time for modified jetcat-mod
##echo "Current Time:  $(date +%T)"
##echo "Start Time:    $starttime"
## add display of last four lines of ncftp stderr if any.
    echo -n "ncftpstatus: "
    ncftpstatus=$(tail -n4 $ncftpstat)
    printf "%s\n" "$ncftpstatus"
    printf "%s\n" "XXX"
    sleep 5
  done
  ) |
  $DIALOG --backtitle "$backtitle" --title "Working..." --clear --gauge "One moment..." 22 75
## Outputs start time and current time, so it can be checked if one isn't around at end
## of process. Also, note one can use Ctrl-Alt F2 to switch to another screen to review
## the file contents or use the special command option.
#  printf "%s\n\n" "Last 5 lines of time log" >/tmp/time
#  tail -n5 $progout >>/tmp/time
  printf "\n\n%s\n\n" "Last 5 lines of time log with no tabs" >/tmp/time
  tail -n5 $progout | sed -e 's/\t/ /g' -e 's/%    /%/' >>/tmp/time
## removed date process since jetcat-mod does a better job
## echo "$starttime $(date +%T)">/tmp/time
  rm $progout
  touch $progout
## Added a pause to let the user see final results before it returns.
}
