# SPDX-License-Identifier: GPL-2.0-or-later

f_mbr()
{
  local mbrimagename mbrimagename2 specialcommand retvalnetback choicenetback disk xcmd
  local image_mount=$2
#                "M: MBR")
  if [ "$1" = "NET" ] ; then
    mbrimagename=$netimagename
  else
    mbrimagename=$localimagename
  fi
  $DIALOG --colors --pause "\Z1Note: \Z4The MBRBACK and MBRRESTORE only copy \
\nthe 512 byte boot sector and the Physical Partition Table.\
\nIt doesn't include the logical Partitions.\
\nThose are stored in EBR.\
\nThe MBRBACK2 and MBRRESTORE2 attempt to copy the EBRs as well,\
\nBUT it assumes standard track aligned partitions, and my not work\
\nIf you have Logical Partitions, Please do a Disk Backup."  15 70 10
  $DIALOG --colors --radiolist "MBR BACKUP OR RESTORE\n\nThis copies the mbr and\
\nphysical partition table\
\n\Z1\Zr\ZbUse Space Bar to select Option\Zn"  0 0 0 \
  "MBRBACK" "Backup the MBR" off \
  "MBRRESTORE" "Restore the MBR" off \
  "MBRBACK2" "Backup the MBR and EBRs" off \
  "MBRRESTORE2" "Restore the MBR and EBRs" off \
  "GPTBACK" "Backup the GPT " off \
  "GPTRESTORE" "Restore the GPT" off 2> /tmp/mbr
  specialcommand=$(cat /tmp/mbr)
  if [ "$specialcommand" = "MBRBACK" ] ; then
    f_radiolist "BACKUP" "Choose Disk ONLY to backup MBR\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$disklist" 2> $tempfilenetback
    retvalnetback=$?
    choicenetback=$(cat $tempfilenetback)
    case $retvalnetback in
      $DIALOG_OK)
      disk=/dev/$choicenetback
      if [ "$1" = "NET" ] ; then
        xcmd="(dd bs=512 count=1 if=$disk 2>/dev/null | ncftpput $ncftpopt -m $useridpass -c -d /tmp/out $server $ftppath/$mbrimagename 2>>$ncftpstat) "
        sh -c "$xcmd"
      else
        dd bs=512 count=1 if="$disk" of="$image_mount/$mbrimagename" 2>/dev/null
      fi
    esac
  fi
## GPTBACK
  if [ "$specialcommand" = "GPTBACK" ] ; then
    f_radiolist "BACKUP" "Choose Disk ONLY to backup GPT\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$disklist" 2> $tempfilenetback
    retvalnetback=$?
    choicenetback=$(cat $tempfilenetback)
    case $retvalnetback in
      $DIALOG_OK)
      disk=/dev/$choicenetback
      if [ "$1" = "NET" ] ; then
        sgdisk -b $mbrimagename $disk
        ncftpput $ncftpopt -m $useridpass -d /tmp/out $server $ftppath $mbrimagename 2>>$ncftpstat
      else
        sgdisk -b "$image_mount/$mbrimagename" "$disk" 2>/dev/null
      fi
      esac
  fi
## MBRBACK2
  if [ "$specialcommand" = "MBRBACK2" ] ; then
    f_radiolist "BACKUP" "Choose Disk ONLY to backup MBR\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$disklist" 2> $tempfilenetback
    retvalnetback=$?
    choicenetback=$(cat $tempfilenetback)
    
    case $retvalnetback in
      $DIALOG_OK)
      disk=/dev/$choicenetback
      sfdisk -d $disk > $(echo $disk | sed 's_/dev/__g').partition.table.$(date +%F).txt
      echo "sfdisk -f $disk <$(echo $disk | sed 's_/dev/__g')mbr.$(date +%F).txt" >>rest.mbr
## Added code to copy mbr and all space before first partition.
      dd bs=4M count=1 if=$disk  of=mbr
      echo dd of=$disk if=mbr bs=1024 >>rest.mbr
      echo "hdparm -z $disk" >>rest.mbr
      mbrimagename2=$(echo $mbrimagename | sed -e 's/.tar//g' -e 's/.gz//g');
      echo $mbrimagename2
      f_partdiskinfo $disk
      tar -cvf $mbrimagename2.tar rest.mbr /tmp/diskinfo2 $(echo $disk | sed 's_/dev/__g').partition.table.$(date +%F).txt
      if [ -f $mbrimagename2.tar.gz ] ; then
        rm $mbrimagename2.tar.gz
      fi
      gzip $mbrimagename2.tar
      if [ "$1" = "NET" ] ; then
        xcmd="(cat $mbrimagename2.tar.gz | ncftpput $ncftpopt -m $useridpass -c -d /tmp/out $server $ftppath/$mbrimagename2.tar.gz 2>>$ncftpstat)"
        sh -c "$xcmd"
      else
        cp "$mbrimagename2.tar.gz" "$image_mount/"
      fi
      sleep 10
    esac
  fi
  if [ "$specialcommand" = "MBRRESTORE" ] ; then
    f_radiolist "RESTORE" "Choose Disk ONLY to restore MBR\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$disklist" 2> $tempfilenetback
    retvalnetback=$?
    choicenetback=$(cat $tempfilenetback)
    case $retvalnetback in
      $DIALOG_OK)
      disk=/dev/$choicenetback
      if [ "$1" = "NET" ] ; then
        xcmd="(ncftpget $ncftpopt $useridpass -c -V -d /tmp/out $server $ftppath/$mbrimagename 2>>$ncftpstat | dd bs=512 count=1 of=$disk 2>/dev/null) "
        sh -c "$xcmd"
      else
        dd bs=512 count=1 if="$image_mount/$mbrimagename" of="$disk" 2>/dev/null
      fi
      sleep 2
      hdparm -z $disk 2>/dev/null
      sleep 2
      part_info
    esac
  fi
#GPTRESTORE
  if [ "$specialcommand" = "GPTRESTORE" ] ; then
    f_radiolist "RESTORE" "Choose Disk ONLY to restore MBR\n\Z1\Zr\Zb(Use Space Bar)\Zn\nSelect from:" "$disklist" 2> $tempfilenetback
    retvalnetback=$?
    choicenetback=$(cat $tempfilenetback)
    case $retvalnetback in
      $DIALOG_OK)
      disk=/dev/$choicenetback
      if [ "$1" = "NET" ] ; then
        ncftpget $ncftpopt $useridpass -V -d /tmp/out $server $ftppath/$mbrimagename . 2>>$ncftpstat
        sgdisk -l $mbrimagename $disk
      else
        sgdisk -l "$image_mount/$mbrimagename" "$disk"
      fi
      part_info
    esac
  fi
#GPTRESTORE
  if [ "$specialcommand" = "MBRRESTORE2" ] ; then
    $DIALOG --backtitle "$backtitle" \
    --title "RESTORE2" \
    --defaultno \
    --yesno "This is a critical operation to the disk\
\nit will overwrite the MBR and EBRs to the original\
\ndisk device that was used to create backup of the MBR.\
\nBe 100% sure before selecting YES or you will wipe out the disk\
\nIf in doubt do a Disk Image of the device.\
\nSelect Carefully:" 0 0
    retvalnetback=$?
    case $retvalnetback in
      $DIALOG_OK)
      if [ "$1" = "NET" ] ; then
        xcmd="(ncftpget $ncftpopt $useridpass -V -d /tmp/out $server . $ftppath/$mbrimagename 2>>$ncftpstat ) "
        sh -c "$xcmd"
        gzip -d $mbrimagename
        tar -xvf $(echo $mbrimagename | sed 's/.gz//g' );
      else
        local mbrarchive="$image_mount/$mbrimagename"
        gzip -dc "$mbrarchive" | tar -xvf - || return
      fi
      $DIALOG --backtitle "$backtitle" \
      --pause "MBRRESTORE2 uses a script created by MBRBACK2\
\nThe script copies the tracks with the MBR and EBRs\
\nThe script contains the original device\
\nThe script will be opened with nano\
\nand you can change it if necessary\
\nin both rest.mbr and sfdisk.sav files\
\nOr reboot if not 100% sure\
\nOtherwise use Ctrl-X to save and run script" 15 60 20
      nano rest.mbr
      nano sfdisk.sav
      chmod 755 rest.mbr
      sh rest.mbr
      sleep 10
      part_info
    esac
  fi
}

uuidChange()        # start of masavini modification
{
  local retvaluuidtarget choiceuuidtarget uuidtarget partitions partition oldUUID newUUID filesystem
  part_info
  f_radiolist "SELECT DISK" "Choose Disk to Change UUID drive.\n\Z1\Zr\Zb(Use Space Bar)\Zn\n\
  Select from:" "$disklist" 2> /tmp/uuidtarget
  retvaluuidtarget=$?
  choiceuuidtarget=$(cat /tmp/uuidtarget)
  case $retvaluuidtarget in
    $DIALOG_OK)
    uuidtarget=/dev/$choiceuuidtarget
    f_partdiskinfo "$uuidtarget" "UUID TARGET DISK INFO"
    partitions=$(fdisk -l $uuidtarget | grep "^$uuidtarget" | awk '{print $1}')
    for partition in $partitions;
    do
      oldUUID=$(blkid | grep "^$partition" | sed -e "s/.*UUID=\"//" -e "s/\".*//")
      newUUID=$oldUUID
      while [ "$newUUID" = "$oldUUID" ];
      do
        filesystem=$(blkid $partition | sed -e "s/.*TYPE=\"//" -e "s/\".*//")
        case $filesystem in
          ext2|ext3|ext4)
          tune2fs -U $(uuidgen) $partition > /dev/null
          newUUID=$(blkid | grep "^$partition" | sed -e "s/.*UUID=\"//" -e "s/\".*//")
          ;;
          swap)
          mkswap -U $(uuidgen) $partition > /dev/null
          newUUID=$(blkid | grep "^$partition" | sed -e "s/.*UUID=\"//" -e "s/\".*//")
          ;;
          *)
          echo "bubu"
          newUUID="bubu"  # will surely exit the while loop
          ;;
        esac
      done
    done
  esac
}        # end of masavini modification
