# SPDX-License-Identifier: GPL-2.0-or-later

f_userpass()
{
  ftp_auth_input=$useridpass
## Added to support user:password format conversion to ncftp format
  if [ -n "$useridpass" ]; then
    if [ $(echo $useridpass | awk '{print $1;}' -) != "-u" ] ; then
      useridpass=$(echo $useridpass | awk -F: '{print "-u " $1 " -p " $2;}' -)
    fi
  fi
}

f_chk_value_net()
{
  if [ "$ipaddress" = "" ] ; then
    f_msgbox "ERROR" "No Network IP Address for $device set!\n->Back to Main Menu."
    return 1
  fi
  if [ "$server" = "" ] ; then
    f_msgbox "ERROR" "No FTP IP Address set!\n->Back to Main Menu."
    return 1
  fi
  if [ "$netzip" = "" ] ; then
    f_msgbox "WARNING" "Compression not defined, using default\nCompression: None"
    netzip=None
  fi
  if [[ -z $netimagename ]]; then
    netimagename=$(f_default_image_name "$netzip")
    f_msgbox "WARNING" "No filename for image set, using default\nFilename: $netimagename"
  fi
}

f_find_network_devices()
{
  local interface kind
  network_devices=()
  for interface in /sys/class/net/*; do
    if read -r kind 2>/dev/null < "$interface/type" && [ "$kind" = 1 ]; then
      network_devices+=("${interface##*/}")
    fi
  done
}

f_read_network_ip()
{
  ipaddress=
  if [ -n "$device" ]; then
    ipaddress=$(ip -4 addr show dev "$device" 2>/dev/null | awk '$1 == "inet" {sub(/\/.*/, "", $2); print $2; exit}')
  fi
}

f_configure_network_ip()
{
  if [ -z "$device" ]; then
    f_msgbox "NO NETWORK DEVICE" "Use Pick device to select a network interface."
    return
  fi
  local result
  if [ "$1" = dhcp ]; then
    $DIALOG --infobox "Requesting a DHCP address on $device..." 5 65
    ifconfig "$device" up 2>/dev/null &&
      udhcpc -n -t 8 -T 5 -i "$device" -s "$dbak_lib/udhcpc.sh" >/dev/null 2>&1
    result=$?
  else
    ifconfig "$device" "$1" up 2>/dev/null
    result=$?
  fi
  f_read_network_ip
  if [ "$result" != 0 ] || [ -z "$ipaddress" ]; then
    f_msgbox "NETWORK ADDRESS NOT SET" "Could not set a usable IPv4 address on $device."
  fi
}

f_pick_network_device()
{
  local interface
  f_find_network_devices
  if [ "${#network_devices[@]}" -eq 0 ]; then
    f_msgbox "NO NETWORK DEVICE" "No Ethernet device found."
    return
  fi
  local -a device_options
  for interface in "${network_devices[@]}"; do
    device_options+=("$interface" "Ethernet device" off)
  done
  $DIALOG --clear --backtitle "$backtitle" --title "PICK DEVICE" \
    --radiolist "Use Space Bar to choose the network device." 0 0 0 "${device_options[@]}" \
    2> "$tempfiledevice" || return
  interface=$(cat "$tempfiledevice")
  if [ -n "$interface" ]; then
    device=$interface
    printf '%s\n' "$device" >/tmp/device
  fi
}

f_set_network_ip()
{
  local address
  f_inputbox "SET IP ADDRESS" "Enter a static IPv4 address, or leave blank to use DHCP." \
    2> "$tempfileip" || return
  address=$(cat "$tempfileip")
  f_configure_network_ip "${address:-dhcp}"
}

f_has_boot_option()
{
  grep -Eq "(^|[[:space:]])$1([[:space:]]|$)" /proc/cmdline
}

f_init_network()
{
  [ "$network_initialized" = yes ] && return 0
  network_initialized=yes

  f_find_network_devices
  read -r device 2>/dev/null < /tmp/device
  device=${requested_device:-$device}
  if [ -z "$device" ] || [ ! -d "/sys/class/net/$device" ]; then
    device=${network_devices[0]}
  fi
  f_read_network_ip

  if [ -n "$requested_device" ] && [ "$device" != "$requested_device" ]; then
    f_msgbox "NETWORK DEVICE NOT FOUND" "Could not find $requested_device. Use Pick device to choose an interface."
  elif [ -n "$requested_ip" ]; then
    f_configure_network_ip "$requested_ip"
  elif f_has_boot_option nodhcp; then
    if [ -n "$device" ]; then
      ifconfig "$device" up 2>/dev/null
    fi
  elif [ -z "$ipaddress" ]; then
    if [ -n "$requested_device" ]; then
      "$dbak_lib/ifcheck2.sh" "$device"
    else
      "$dbak_lib/ifcheck2.sh" "${network_devices[@]}"
      read -r device 2>/dev/null < /tmp/device
      if [ -z "$device" ] || [ ! -d "/sys/class/net/$device" ]; then
        device=
      fi
    fi
  fi

  if [ -n "$device" ]; then
    printf '%s\n' "$device" >/tmp/device
  fi
  if f_has_boot_option telnetd=yes && ! pidof telnetd >/dev/null; then
    telnetd
  fi
}

d_netmenu()
{
  local link_status
  f_read_network_ip
  speed=
  duplex=
  if [ -n "$device" ]; then
    link_status=$(ethtool "$device" 2>/dev/null)
    speed=$(awk '/Speed:/ {print $2}' <<< "$link_status")
    duplex=$(awk '/Duplex:/ {print $2}' <<< "$link_status")
  fi
  $DIALOG --clear --backtitle "$backtitle" \
  --title "NETWORK BACKUP / RESTORE" \
  --menu "" 0 78 0 \
  "A: Pick device"  "Ethernet device ($device $speed $duplex)" \
  "B: Set IP Address"  "Static IPv4 or DHCP ($ipaddress)" \
  "C: Network Share" "Image files on CIFS (SMB), SSHFS or NFS" \
  "D: Config FTP"  "FTP server IP or hostname ($server)" \
  "E: Config useridpass"  "useridpass ($useridpass)" \
  "F: Config filename"  "filename on FTP ($netimagename)" \
  "G: Compression"  "compression types ($netzip)" \
  "K: Compression Option" "$(f_compression_summary "$netzip" "${net_compression_levels[$netzip]-}" "Available for Zstd and XZ")" \
  "L: Compression Benchmark" "Measure CPU compression performance" \
  "H: Backup"  "Backup drive/partition to FTP server" \
  "I: Restore"  "Restore drive/partition from FTP server" \
  "M: MBR" "MBR/GPT Backup and Physical Partition Table" \
  "N: NTFSCLONE Backup"  "Backup NTFS partition to FTP server" \
  "O: NTFSCLONE Restore" "Restore NTFS partition from FTP server" \
  "P: Path to Image Directory" "Default directory ($ftppath)" \
  "S: Special Commands" "example: route, ping, busybox, etc.." \
  "T: Display Time"  "result after transfer.." \
  "U: UDP-MULTICAST-CLIENT"  "UDP Multi-cast receive an image/drive" \
  "W: UDP-MULTICAST-SERVER"  "UDP Multi-cast send an image/drive" 2> $tempfilenetmenu
}

d_udpinfo()
{
  $DIALOG --clear --backtitle "$backtitle" \
  --title "UDP MULTICAST INFORMATION" \
  --msgbox "Be careful: Using UDP Multicast creates high traffic on\
\nyour network devices (i.e. routers, switches, hubs, ...)\
\nand - depending on compression - possibly high load on\
\nboth client and server. Please visit\
\nhttp://udpcast.linux.lu/\
\nand read the manual if you would like to use additional\
\noptions like '--async --max-bitrate 10m --fec 8x8'\
\n(to use 1 peer, async transfer, limit transfer to 80M and use\
\n8x8 matrix of interleave x redundancy error correction)\
\nor others. Default is NO option set.\
\n\nYou might encounter re-xmits which should(!) be no prob." 0 0
}

f_read_ftp_image()
{
  local -a options auth
  read -r -a options <<< "$ncftpopt"
  f_ftp_auth_args auth
  ncftpget "${options[@]}" "${auth[@]}" -c -V "$server" "$ftppath/$netimagename"
}

f_receive_udp_image()
(
  set -o pipefail
  local target=$1
  shift
  udp-receiver "$@" --interface "$device" --file /proc/self/fd/1 --pipe cat |
    f_restore_image_stream "$netzip" dd bs=4M "of=$target" status=none
)

f_network_menu()
{
  local retvalftp retvalnetback retvalnetname retvaludpoption status
  local choicenetrest disk rest files filelist i menu_choice restore_type restore_choices restore_prompt
  local -a udp_options
  f_init_network
  while d_netmenu
  do
    menu_choice=$(<"$tempfilenetmenu")
    case $menu_choice in
    "A: Pick device")
      f_pick_network_device;;
    "B: Set IP Address")
      f_set_network_ip;;
    "C: Network Share")
      f_image_menu /mnt/network;;
    "M: MBR")
    f_mbr "NET";;
    "D: Config FTP")
    f_inputbox "CONFIG FTP" "Enter IP Address or hostname of FTP Server.\nExample: 192.168.0.1\n\nFTP IP:" 2> $tempfileftp
    retvalftp=$?
    case $retvalftp in
      $DIALOG_OK)
      server=$(cat $tempfileftp);;
      $DIALOG_ESC)
      if test -s "$tempfileftp" ; then
        server=$(cat $tempfileftp)
      fi;;
    esac;;
    "F: Config filename")
##@ Added 4/13/2013 Show message while waiting
    dialog --timeout 1 --ok-label "Please Wait"  --msgbox "Retrieving List of Files" 5 28 2>/dev/null
### Added this since a user report error if Directory was empty.
### This should add a dummy file that goes at end of list
    echo "END_OF_LIST" > "{END_OF_LIST}"
    ncftpput -m $useridpass $server $ftppath/ {END_OF_LIST} 2>/tmp/error
##@ Added 6/14/2009 to Provide user feedback if Write Access doesn't work
##@ or Userid or Password Fail
    status=$?
    if [ "$status" != "0" ] ; then
      $DIALOG --backtitle "$backtitle" \
      --pause "Upload Process Failed\n\nCheck FTP Write Access \
\nCheck Userid / Password\
\nIf Restoring Image Only - OK\
\nncftpput Status - $status \
\n0 Success. \
\n1 Could not connect to remote host. \
\n2 Could not connect to remote host - timed out. \
\n3 Transfer failed. \
\n4 Transfer failed - timed out. \
\n5 Directory change failed. \
\n6 Directory change failed - timed out. \
\n7 Malformed URL. \
\n8 Usage error." 23 60 10
    fi
##@ Added 5/25/2009 Show Date and Size
    files=$(ncftpls -l $useridpass ftp://$server/$ftppath/ | awk '{printf("%s/_(%s-%s-%s)_%.4fGB\n",$9,$6,$7,$8,$5/1024/1024/1024)}' | grep -v 'lost+found' | grep -v 'ncftpls:')
    filelist="$(echo Enter File_Date_Size on)"
    for i in $files
    do
      filelist="$filelist $(echo $i off)"
    done
    filelist=$(echo $filelist | sed -e 's/\// /g' -e 's/_(/(/g')
    f_radiolist "BACKUP" "Choose Enter for New File Name\n\Z1\Zr\Zb(Use Space Bar)\Zn\n or Select from following files:" "$filelist" 2> $tempfilenetname
    retvalnetback=$?
    if [ "$retvalnetback" != "0" ] ; then
      echo "Enter" >$tempfilenetname
    fi
    netimagename=$(cat $tempfilenetname)
    if [ "$netimagename" = "Enter" ] ; then
      f_inputbox "CONFIG FILENAME" \
      "Enter filename of the stored image. \
\nExample: $(f_default_image_name "$netzip") \
\nMBR Example: hda_workstartion2.tar.gz \
\n\nFilename:" 2> $tempfilenetname
      retvalnetname=$?
      case $retvalnetname in
        $DIALOG_OK)
        netimagename=$(cat $tempfilenetname);;
        $DIALOG_ESC)
        if test -s $tempfilenetname ; then
          netimagename=$(cat $tempfilenetname)
        fi;;
      esac
    fi;;
    "P: Path to Image Directory")
    f_inputbox "Image Directory" "Enter image directory of the stored image. \
\nCurrent setting: $ftppath\n\nDirectory:" 2> $tempfilenetname
    retvalnetname=$?
    case $retvalnetname in
      $DIALOG_OK)
      ftppath=$(cat $tempfilenetname)
      if [ -z $ftppath ]; then
        ftppath="."
      fi;;
      $DIALOG_ESC)
      ftppath=img;;
    esac;;
## ncftp utility allows for userid and password to be set
## with the -u userid -p password values.
## Added a variable to contain these values.
    "E: Config useridpass")
    f_inputbox "CONFIG USERIDPASS" "Enter userid and password option. \
\nExample: -u userx -p password\n          or userx:password\n\nOptions:" 2> $tempfilenetname
    retvalnetname=$?
    case $retvalnetname in
      $DIALOG_OK)
      useridpass=$(cat $tempfilenetname)
## Added to support user:password format conversion to ncftp format
      f_userpass;;
      $DIALOG_ESC)
      if test -s $tempfilenetname ; then
        useridpass=$(cat $tempfilenetname)
## Added to support user:password format conversion to ncftp format
        f_userpass
      fi;;
    esac;;
    "G: Compression")
      f_pick_compression netzip "$tempfilenetzip";;
    "K: Compression Option")
      f_set_compression_level "$netzip" net_compression_levels "$tempfilenetzip";;
    "L: Compression Benchmark")
      f_test_compression "$netzip" "${net_compression_levels[$netzip]-}";;
    "H: Backup")
      f_backup_ftp raw;;
    "N: NTFSCLONE Backup")
      f_backup_ftp ntfs;;
#### Adding option to multi-cast image to many machines at one time
#### with multi-cast instead of uni-cast.
    "U: UDP-MULTICAST-CLIENT")
    if [ "$ipaddress" = "" ] ; then
      f_msgbox "ERROR" "No Network IP Address for $device set!\n->Back to Main Menu."
      continue
    fi
### 2012/01/21
    d_udpinfo
    f_inputbox "Set UDP options" \
    "Enter additional options for udp-sender. \
\nExample: --async --max-bitrate 80m --fec 8x8 \
\nNote: Best to use no additional options first \
\n\nEnter options:" 2> $tempfileudpoption
    retvaludpoption=$?
    case $retvaludpoption in
      $DIALOG_OK)
      udpoption=$(cat $tempfileudpoption);;
      $DIALOG_ESC)
      if test -s $tempfileudpoption ; then
        udpoption=$(cat $tempfileudpoption)
      fi;;
    esac
### 2012/01/21
    f_radiolist "RESTORE" "Choose Drive or Partition to restore/receive\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" \
      "$partlist" 2>"$tempfilenetback" || continue
    disk=/dev/$(<"$tempfilenetback")
    if [[ ! -b $disk || ! -w $disk ]]; then
      f_msgbox "RESTORE TARGET UNAVAILABLE" "Select an available block device."
      continue
    fi
    f_yesno "ABOUT TO UDP-RECEIVE" \
      "Local IP Address: $ipaddress\nCompression: $netzip\nDestination Drive: $disk\n\nAre you sure?" || continue
    read -r -a udp_options <<< "$udpoption"
    if f_receive_udp_image "$disk" "${udp_options[@]}"; then
      echo "10 Second Pause"
      sleep 10
    else
      f_msgbox "UDP RESTORE FAILED" "Check the sender and select the matching compression format."
    fi;;
    "W: UDP-MULTICAST-SERVER")
    if [ "$ipaddress" = "" ] ; then
      f_msgbox "ERROR" "No Network IP Address for $device set!\n->Back to Main Menu."
      continue
    fi
    d_udpinfo
    f_inputbox "Set UDP options" \
    "Enter additional options for udp-sender. \
\nExample: --async --max-bitrate 80m --fec 8x8 \
\nNote: Best to use no additional options first \
\n\nEnter options:" 2> $tempfileudpoption
    retvaludpoption=$?
    case $retvaludpoption in
      $DIALOG_OK)
      udpoption=$(cat $tempfileudpoption);;
      $DIALOG_ESC)
      if test -s $tempfileudpoption ; then
        udpoption=$(cat $tempfileudpoption)
      fi;;
    esac
    f_backup_udp "$udpoption";;
    "S: Special Commands")
    f_specialopt;;
    "T: Display Time")
    f_textbox "TIME RESULTS" /tmp/time;;
    "I: Restore"|"O: NTFSCLONE Restore")
    f_chk_value_net || continue
    if [[ $menu_choice == "O: NTFSCLONE Restore" ]]; then
      restore_type=ntfs
      restore_choices=$partonly
      restore_prompt="Choose NTFS partition to restore the image to"
    else
      restore_type=raw
      restore_choices=$partlist
      restore_prompt="Choose drive or partition to restore the image to"
    fi
    f_radiolist "RESTORE" "$restore_prompt\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" \
      "$restore_choices" 2>"$tempfilenetrest" || continue
    choicenetrest=$(<"$tempfilenetrest")
    if [[ -z $choicenetrest ]]; then
      f_msgbox "ERROR" "Select a disk or partition with Space Bar."
      continue
    fi
    rest=/dev/$choicenetrest
    f_yesno "ABOUT TO RESTORE" \
      "Local IP Address: $ipaddress\nFTP image: $server/$ftppath/$netimagename\nCompression: $netzip\nTarget: $rest\n\nAre you sure?" || continue
    f_run_image_restore "$restore_type" "$rest" "$netzip" f_read_ftp_image || continue
    restartcheck;;
    esac
  done
}
