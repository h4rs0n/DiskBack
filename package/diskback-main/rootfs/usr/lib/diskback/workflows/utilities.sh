# SPDX-License-Identifier: GPL-2.0-or-later

d_utilities()
{
  $DIALOG --clear --backtitle "$backtitle" \
  --title "UTILITIES" \
  --menu "Choose one of the following options:\n\n" 0 78 15 \
  "A: System info" "Show drives, partitions and models" \
  "B: dmesg"       "Display dmesg Information" \
  "C: ftp"         "Start ftp server using startftpd script" \
  "D: hdparm"      "Set 32-bit I/O and UDMA66 (NEW hardware only!)" \
  "F: ntpclient"   "Set the time to a ntp time server (GMT)" \
  "G: telnetd"     "Start telnetd server to allow telnet" \
  "H: Zero-Tool"   "Zero-out free space on a partition" \
  "I: PrepDisk"    "Clean disk using trimfs and zerofree"\
  "J: ddrescue"    "Rescue defective drive and clone to new one" \
  "K: Parted"      "Launch 'parted' partition manager (EXPERT USE!)" \
  "L: TestDisk" "Scan and Repair Disk partitions" \
  "M: Validate Partition" "Uses f3write and f3read to test partition" \
  "S: Special Commands" "example: route, ping, busybox, etc.." \
  "U: UUID RESET" "Create new UUID for partitions on disk" 2> $tempfileutilmenu
}

d_ddrescue()
{
  $DIALOG --clear --backtitle "$backtitle" \
  --title "DDRESCUE" \
  --menu "Choose one of the following options:\n\n" 0 0 0 \
  "Source"  "Select (defective) source drive ($choiceddressource)" \
  "Target"  "Select (new/clean) target drive ($choiceddrestarget)" \
  "HELP"    "ddrescue help screen" \
  "Options" "Additional Runtime Options ($ddoptadd)" \
  "Rescue"  "Rescue the drive now!" 2> $tempfileddres
}

cleandrive8.dialog()
{
  f_radiolist "PICK DRIVE" "Choose drive to write to/read from.\n(Use Space Bar)\
\nThe drive that contains or will contain the image\
\nSupported FS are:\
\next2. ext3, ext4, reiserfs - Linux\
\nfat32 - Windows95/98/NT/2k/XP\
\nntfs - Windows NT/2k/XP\
\n\nSelect partition (example: /dev/hda1):" "$partonly"  2> /tmp/filelocaldrive
  retvallocaldrive=$?
  choicelocaldrive=$(cat /tmp/filelocaldrive)
  if [ -n "$choicelocaldrive" ]; then
    case $retvallocaldrive in
      $DIALOG_OK)
      localdrive=$choicelocaldrive
      umount /mnt/local 2>/dev/null
      chkswap=$(blkid /dev/$localdrive | grep swap)
      mount /dev/$localdrive /mnt/local >/tmp/mount 2>&1
      retvalmount=$?
      if [ $retvalmount != 0 ] ; then
        if [ -z "$chkswap" ]; then
          f_textbox "ERROR" /tmp/mount
        fi
        umount /mnt/local 2>/dev/null
        if [ -n "$chkswap" ]; then
          echo "Clearing SWAP partition"
          BLKID2=$(blkid /dev/$localdrive | cut -f 2 -d:)
          LABEL=""
          UUID=""
          for a in $BLKID2
          do
            export "${a?}"
          done
          LABEL=$(echo $LABEL | tr -d \")
          UUID=$(echo $UUID | tr -d \")
          dd if=/dev/zero bs=20M of=/dev/$localdrive
          mkswap /dev/$localdrive -U $UUID -L "$LABEL"
          echo "Done"
          sleep 10
        fi
        localdrive=""
        umount /mnt/local 2>/dev/null
      else
        cd /mnt/local || exit
        chkvfat=$(blkid /dev/$localdrive | grep vfat)
        if [ -z "$chkvfat" ]; then
          {
            msg="Clearing Free Space on /dev/$localdrive"
            freesize=$(df . | grep % | grep / | awk '{print $1 - $2}')
            original=$(df . | grep % | grep / | awk '{print $4}')
            testx=$(df . | grep % | grep / | cut -b1-1)
            if [ " " = "$testx" ]; then
              freesize=$(df . | grep % | grep / | awk '{print $1 - $2}')
              original=$(df . | grep % | grep / | awk '{print $4}')
            else
              freesize=$(df . | grep % | grep / | awk '{print $2 - $3}')
              original=$(df . | grep % | grep / | awk '{print $5}')
            fi
            printf "%s\n" "$freesize $original"
            dd if=/dev/zero bs=2M 2>/dev/null | jetcat-mod $freesize 2>/tmp/progress.out >0bits &
            progress
            cat /tmp/progress.out
           $DIALOG --sleep 10 --infobox "REMOVING 0bits FILE" 5 25
           rm 0bits #&
          }
        else
          lblank7
        fi
        $DIALOG --sleep 10 --infobox "Drive Should now have all free space cleared" 5 50
      fi;;
    esac
    cd /
    umount /mnt/local 2>/dev/null
  fi
}

hibpage()
{
  backtitle="Program to Remove Pagefile.sys and Hiberfil.sys"
  f_radiolist "PICK DRIVE" "Pick Partition to erase PAGE/HIBERNATION FILE\n(Use Space Bar)\
\nSupported FS are:\
\nfat32 - Windows95/98/NT/2k/XP\
\nntfs - Windows NT/2k/XP\
\n\nSelect partition (example: /dev/hda1):" "$partonly"  2> /tmp/filelocaldrive
  retvallocaldrive=$?
  choicelocaldrive=$(cat /tmp/filelocaldrive)
  if [ -n "$choicelocaldrive" ]; then
    case $retvallocaldrive in
      $DIALOG_OK)
      localdrive=$choicelocaldrive
      umount /mnt/local 2>/dev/null
      mount /dev/$localdrive /mnt/local >/tmp/mount 2>&1
      retvalmount=$?
      if [ $retvalmount != 0 ] ; then
        f_textbox "ERROR" /tmp/mount
        localdrive=""
        umount /mnt/local
      fi;;
    esac
    cd /mnt/local || exit
    clear
    result=""
    if [ -e hiberfil.sys ] ; then
      result="Found Hiberfil.sys and removed\n"
      rm hiberfil.sys
    else
      result="No Hiberfil.sys found\n"
    fi
    if [ -e pagefile.sys ] ; then
      result=$result"Found Pagefile.sys and removed"
      rm pagefile.sys
    else
      result=$result"No Pagefile.sys found"
      
    fi
    $DIALOG --sleep 10 --infobox "$result" 5 50
    cd /
    umount /mnt/local
  fi
}

f_specialopt()
{
## added the ability to run other commands within the script
## This includes all the functions that are included in the busybox
## system. There were a number of symbolic links on the original $projectname
## that actually where not included in the build of busybox.
## I rebuilt the busybox to include all the commands that had symbolic
## links that I could find in busybox. Running busybox will show the
## list of commands. The only ones that I could not find in the current
## busybox were dutmp, loadacm and update. Many of the commands probable
## are not needed, but since the links where already included I built them
## into the busybox.
## There are also a number of other programs in addition to the busybox collection
## bc, bzip2, jetcat-mod, ncftpget, ncftpls, ncftpput, 
## split, tr, wc, brep, bash, cat, dialog, busybox, hdparm, dd_rescue, dd_rhelp, parted
## some of these are used in other options of the $projectname.
## Change dd_rescue and dd_rhelp to ddrescue
# "S: Special Commands")
  f_inputbox "Run Special Commands" \
  "Enter Commands to run. \
\nExample:  route, ping -c 10 ipaddress, ifconfig \
\n          busybox for list of supported commands \
\nethtool - to set parameters if autoneg doesn't work\
\nFour Special Options  All Case Sensitive that some might find useful\
\n\Z4Buffy\Zn does directory of ftpserver\
\n\Z4Reboot\Zn toggles reboot ($xreboot) after backup/restore\
\n\Z4Poweroff\Zn toggles a poweroff ($xpower) after backup/restore\
\n\Z4Xena\Zn does special route gateway\
\n\Z4blkid\Zn Display blkid partition info\
\n\Z4part_info\Zn Update partition info after changing usb device\
\n  my college network is setup with 4 logical Class C\
\n  networks, but 1 physical network. This command sets\
\n  a direct route rather than going thru the 10M router\
\n  not pretty, but it makes it work at 100M instead of 10\
\n\nEnter Command with parameters (10 second pause):" 2> $tempfileip
  retvalip=$?
  case $retvalip in
    $DIALOG_OK)
    specialcommand=$(cat $tempfileip)
    if [ "$specialcommand" = "Xena" ] ; then
      specialcommand="route add $server gw $ipaddress"
    fi
    if [ "$specialcommand" = "Buffy" ] ; then
      specialcommand="ncftpls $useridpass ftp://$server/$ftppath/"
    fi
    if [ "$specialcommand" = "Reboot" ] ; then
      f_toggle_reboot
      specialcommand="echo xreboot set to $xreboot"
    fi
    if [ "$specialcommand" = "Poweroff" ] ; then
      f_toggle_poweroff
      specialcommand="echo xpower set to $xpower"
    fi
    if [ "$specialcommand" = "part_info" ] ; then
      part_info
      specialcommand="echo Partition info updated"
    fi
## Some commands don't produce output
## So I have it display the command being run
## Before and After, so you can see
## Exactly what you entered
    echo Begin: $specialcommand
    $specialcommand
    echo Done:  $specialcommand
    echo "10 Second Pause"
    sleep 10;;
  esac
}

f_ddrescue_menu()
{
  local retvalddres retvalddressource retvalddrestarget choiceddres
  retvalddres=0
  while [ "$retvalddres" != "1" ]
  do
    d_ddrescue
    retvalddres=$?
    choiceddres=$(cat $tempfileddres)
    case $retvalddres in
      $DIALOG_OK)
      case $choiceddres in
        "Source")
        f_radiolist "SELECT SOURCE" "Choose (defective) source drive to clone.\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$partlist" 2> $tempfileddressource
        retvalddressource=$?
        choiceddressource=$(cat $tempfileddressource)
        case $retvalddressource in
          $DIALOG_OK)
          ddressource=/dev/$choiceddressource
          f_partdiskinfo $ddressource "DDRESCUE SOURCE DISK INFO";;
        esac;;
        "Target")
        f_radiolist "SELECT TARGET" "Choose (new/clean) target drive to clone to.\n\Z1\Zr\Zb(Use Space Bar)\Zn\
\nAttention: Select a drive with at least\
\nthe same capacity. Higher capacity is OK.\
\nSelect from:" "$partlist" 2> $tempfileddrestarget
        retvalddrestarget=$?
        choiceddrestarget=$(cat $tempfileddrestarget)
        case $retvalddrestarget in
          $DIALOG_OK)
          ddrestarget=/dev/$choiceddrestarget
          f_partdiskinfo $ddrestarget "DDRESCUE TARGET DISK INFO";;
        esac;;
        "HELP")
        f_msgbox "ddrescue Help Screen" "$(ddrescue --help)";;
        "Options")
        f_inputbox "Options for ddrescue" "Options to add to ddrescue" 2>$tempfileddoptadd
        ddoptadd=$(cat $tempfileddoptadd);;
        "Rescue")
        if [ "$ddressource" = "" ] ; then
          f_msgbox "ERROR" "No source drive to rescue set!\nMust use SpaceBar to select Disk\n->Back to Main Menu."
          continue
        fi
        if [ "$ddrestarget" = "" ] ; then
          f_msgbox "ERROR" "No target drive for rescue set!\nMust use SpaceBar to select Disk\n->Back to Main Menu."
          continue
        fi
        f_yesno "ABOUT TO RESCUE" "Collected information:\
\nDefective source drive: $ddressource\
\nNew/Clean target drive: $ddrestarget\
\n\nIt might take VERY long to rescue the drive,\
\nbut as long as you do NOT reboot, you can press\
\nCTRL-C at any time and dd_rhelp will continue\
\nfrom the same position it stopped if you re-enter\
\nthis menu. If dd_rhelp is almost done and is only\
\ntrying to read the defective sectors, it is OK to CTRL-C.\
\nNow using DDRESCUE, which has additional options\
\n\nAre you sure?"
        case $? in
          $DIALOG_OK)
          clear
#                     dd_rhelp $ddressource $ddrestarget
          script -c "ddrescue -f $ddoptadd $ddressource $ddrestarget" /tmp/ddrescue.out
          tr -cd '\n -z' </tmp/ddrescue.out | sed 's/\[A//g' | sed 's/Copying non-tried blocks...//g' >/tmp/ddrescue.out2
          f_textbox "DDRESCUE RESULTS" /tmp/ddrescue.out2;;
        esac;;
      esac;;
    esac
  done
}

f_utilities_menu()
{
  local retvalutilmenu choiceutilmenu retvalhdparm choicehdparm hdparmdrive selection
  retvalutilmenu=0
  while [ "$retvalutilmenu" != "1" ]
  do
    d_utilities
    retvalutilmenu=$?
    choiceutilmenu=$(cat $tempfileutilmenu)
    case $retvalutilmenu in
      $DIALOG_OK)
      case $choiceutilmenu in
        "A: System info")
        f_textbox "SYSTEM INFO" /tmp/sysinfo;;
        "U: UUID RESET")
        uuidChange;;
        "D: hdparm")
        f_yesno "WARNING" "This option tries to enable 32-bit I/O mode\
\nand UDMA/66 mode on your IDE Controller and drive.\
\n\nThe system might hang and require a reboot!\
\nUse this option only on quite new computers! \
\n\nContinue at own risk?"
        case $? in
          $DIALOG_OK)
          f_radiolist "HDPARM" "Choose drive(!) to enable.\n\Z1\Zr\Zb(Use Space Bar)\Zn\n\nExample: /dev/hda" "$partlist" 2> $tempfilehdparm
          retvalhdparm=$?
          choicehdparm=$(cat $tempfilehdparm)
          case $retvalhdparm in
            $DIALOG_OK)
            hdparmdrive=/dev/$choicehdparm
            hdparm -c3 -X66 $hdparmdrive >/tmp/hdparmout 2>/dev/null
            f_textbox "HDPARM OUTPUT" /tmp/hdparmout;;
          esac;;
        esac;;
        "S: Special Commands")
        f_specialopt;;
        "F: ntpclient")
        f_inputbox "Set Time using ntp server" "Enter ntp server ip or name" 2>$tempfilentpserver
        ntpclient -s -h $(cat $tempfilentpserver)
        date
        sleep 10;;
        "C: ftp")
        f_msgbox "start ftpd using busybox via tcpsvd" \
        "Basic Anonymous FTP Server\nstartftpd script\nunloads if exit this script"
        "$dbak_lib/startftpd";;
        "G: telnetd")
        f_msgbox "Start telnetd server to allow telnet" \
        "Telnet Server\n"
        telnetd;;
        "B: dmesg")
        dmesg >$tempfiledmesg
        f_textbox "Display dmesg output" $tempfiledmesg;;
        "L: TestDisk")
        testdisk;;
        "M: Validate Partition")
        f_radiolist "VALIDATE" "Choose Partition to Validate\nUses f3write to fill partition then f3read to test\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$partlist" 2> /tmp/select
        selection=$(cat /tmp/select)
        clear
        mount /dev/$selection /mnt/local
        f3write /mnt/local
        f3read /mnt/local >/tmp/result
        rm /mnt/local/*.fff
        umount /mnt/local
        f_textbox "Results of Validate Partition" /tmp/result;;
        "H: Zero-Tool")
        cleandrive8.dialog;;
        "I: PrepDisk")
        "$dbak_lib/prepdisk.sh";;
        "J: ddrescue")
        f_ddrescue_menu;;
        "K: Parted")
        clear
        f_radiolist "Parted" "Choose Disk for Parted to Process\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$disklist" 2> /tmp/parted
        parted /dev/$(cat /tmp/parted);;
      esac;;
    esac
  done
}

f_show_help()
{
  f_textbox "HELP" "$dbak_lib/help"
}
