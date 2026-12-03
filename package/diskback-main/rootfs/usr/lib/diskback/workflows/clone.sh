# SPDX-License-Identifier: GPL-2.0-or-later

d_clicknclone()
{
  $DIALOG --clear --backtitle "$backtitle" \
  --title "CLICK'n'CLONE" \
  --menu "Choose one of the following options:\n\n" 0 0 0 \
  "A: Select source"  "Select source drive ($clonesource)" \
  "B: Select target"  "Select target drive ($clonetarget)" \
  "C: Click'n'Clone"  "Clone the drive now!" \
  "D: Toggle partitions"   "in Selections Options" \
  "S: Special Commands" "example: route, ping, busybox, etc.." \
  "U: UUID RESET" "Create new UUID for partitions on disk" 2>$tempfileclonemenu
}

f_clone_menu()
{
  local retvalclonesource retvalclonetarget clonesize msg
  while d_clicknclone
  do
    case $(cat "$tempfileclonemenu") in
    "D: Toggle partitions")
    f_toggle_disklist;;
    "U: UUID RESET")
    uuidChange;;
    "A: Select source")
    f_radiolist "SELECT SOURCE" "Choose source drive to clone.\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$disklist" 2> $tempfileclonesource
    retvalclonesource=$?
    choiceclonesource=$(cat $tempfileclonesource)
    case $retvalclonesource in
      $DIALOG_OK)
      clonesource=/dev/$choiceclonesource
##echo "Additional hdparm info on disk to confirm it as source" >/tmp/diskinfo
##hdparm -i $clonesource >>/tmp/diskinfo
##printf "\nblkid info:\n" >> /tmp/diskinfo
##blkid $clonesource* >> /tmp/diskinfo
##sed -e 's/  //g' /tmp/diskinfo | fold -w 72 -s >/tmp/diskinfo2
##f_textbox "CLONE SOURCE DISK INFO" /tmp/diskinfo2 ;;
      f_partdiskinfo "$clonesource" "CLONE SOURCE DISK INFO" ;;
    esac;;
    "S: Special Commands")
    f_specialopt;;
    "B: Select target")
    f_radiolist "SELECT TARGET" "Choose target drive to clone to.\n\Z1\Zr\Zb(Use Space Bar)\Zn\nAttention: Select a drive with at least\
\nthe same capacity. Higher capacity is OK.\nSelect from:" "$disklist" 2> $tempfileclonetarget
    retvalclonetarget=$?
    choiceclonetarget=$(cat $tempfileclonetarget)
    case $retvalclonetarget in
      $DIALOG_OK)
      clonetarget=/dev/$choiceclonetarget
##echo "Additional hdparm info on disk to confirm it as target" >/tmp/diskinfo
##hdparm -i $clonetarget >>/tmp/diskinfo
##printf "\nblkid info:\n" >> /tmp/diskinfo
##blkid $clonetarget* >> /tmp/diskinfo
##sed -e 's/  //g' /tmp/diskinfo | fold -w 72 -s >/tmp/diskinfo2
##f_textbox "CLONE TARGET DISK INFO" /tmp/diskinfo2 ;;
      f_partdiskinfo "$clonetarget" "CLONE TARGET DISK INFO" ;;
    esac;;
    "C: Click'n'Clone")
    if [ "$clonesource" = "" ] || [ "$clonesource" = "/dev/" ] ; then
      f_msgbox "ERROR" "No source drive for cloning set!\nMust use SpaceBar to select Disk\n->Back to Main Menu."
      continue
    fi
    if [ "$clonetarget" = "" ] || [ "$clonetarget" = "/dev/" ] ; then
      f_msgbox "ERROR" "No target drive for cloning set!\nMust use SpaceBar to select Disk\n->Back to Main Menu."
      continue
    fi
    if [ "$clonesource" = "$clonetarget" ] ; then
        f_msgbox "WARNING" "Target and source are identical"
        clonetarget=""
        continue
    fi
    f_yesno "ABOUT TO CLONE" "Collected information:\nSource drive: $clonesource\nTarget drive: $clonetarget\n\nAre you sure?"
    case $? in
      $DIALOG_OK)
      clonesize=$(getsize $choiceclonesource)
      pcnt=0
## msg for cloning drive
      msg="$projectname is cloning drive\n"
      dd bs=4M if=$clonesource 2>/dev/null |jetcat-mod $clonesize 2>$progout |dd bs=4M of=$clonetarget 2>/dev/null &
      progress
      restartcheck;;
    esac;;
    esac
  done
}
