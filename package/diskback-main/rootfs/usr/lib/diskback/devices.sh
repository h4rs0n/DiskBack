# SPDX-License-Identifier: GPL-2.0-or-later

part_info()
{
  partitions=$(grep -e hd -e sd -e dm -e nvme   </proc/partitions |awk '{print $4}')
# write systeminfo file
  { printf "========================================\n";  printf "Drive/Partition sizes:\n" ;  grep -e hd -e sd -e dm -e nvme </proc/partitions | awk '{print $4,$3}' |sort;  } >/tmp/sysinfo
  printf "\nDrive models:\n" >> /tmp/sysinfo
  for h in $partitions
  do
    length=${#h}
    if [ $length -lt 4 ]; then
      echo -n "$h" >> /tmp/sysinfo
      hdparm -I /dev/"$h" 2>/dev/null | grep "Model\|Serial\|Firmware\|Transport" >> /tmp/sysinfo 2>/dev/null
    fi
  done
### 2008/5/27 New partlist to have size and partition type.
  partlist="";
  partonly="";
### 2009/3/15 New disklist to have just disks without partitions
  disklist="";
  fdisk -l 2>/dev/null | grep /dev | grep -v Disk | sed s/*/\ / | awk '{print $1,$6$7$8}' | cut -b6-30 >/tmp/partout
  grep -e hd -e sd -e dm -e nvme  </proc/partitions | awk '{print $4,$3}' >/tmp/sysinfo2
  while read LINE
  do
    xxdev=$(echo $LINE | cut -f1 -d" " );
    xxsize=$(echo $LINE | cut -f2 -d" " );
    pad="";
    for a in $( eval echo {${#xxsize}..12} ) ; do pad="$pad"_ ; done
    xxtype="";
    xxtype=$(grep $xxdev\   </tmp/partout 2>/dev/null |  cut -f2 -d" " );
    if [ -z "$xxtype" ]; then
      xxtype="DISK";
### 2009/3/15 New disklist to have just disks without partitions
      disklist="$disklist $(printf "%s %s%s--%s off" $xxdev  $pad $xxsize $xxtype )";
    fi
    partlist="$partlist $(printf "%s %s%s--%s off" $xxdev  $pad $xxsize $xxtype )";
    if [ "$xxtype" != "DISK" ] ; then
      partonly="$partonly $(printf "%s %s%s--%s off" $xxdev  $pad $xxsize $xxtype )";
    fi
  done </tmp/sysinfo2
  { printf "\nblkid info:\n"; blkid ; printf "\nfsarchiver probe info:\n\n"; } >> /tmp/sysinfo
  fsarchiver probe -v 2>> /tmp/sysinfo
  sed -e 's/\] \[/\|/g' < /tmp/sysinfo >/tmp/sysinfo3
  mv /tmp/sysinfo3 /tmp/sysinfo
### End of addition
  FSARCH=$(which fsarchiver )
  if [ -n "$FSARCH" ] ; then
### Added since part_info2 doesn't seem to support /dev/cciss partitions.
#   testcciss=$(echo $disklist | grep "/dev/cciss")
#   if [ -z "$testcciss" ] ; then
    part_info2
#   fi
  fi
}

part_info2()
{
  partonly="";
  partlist="";
  disklist="";
#LC_ALL=C added since regular sort was sorting sda after sda# options.
#busybox sort works correctly, but if one uses script on anther version
#it might sort incorrectly. dm stuff added to put lvm partition at end.
## Added -e 's-!-/-g' to change cciss!c0d0p0 to cciss/c0d0p0 and others.
  fsarchiver probe -v 2>&1 | grep -v ram0 | grep -v = | grep \\[ | sed 's/dm/zz/g' | LC_ALL=C sort | sed -e 's/ /@/g' -e 's/zz/dm/g' -e 's-!-/-g' >/tmp/sysinfo2
  while read LINE
  do
    xxdev=$(echo $LINE | cut -b2-17 | sed 's/@//g' );
    xxdev2=$(echo $LINE | cut -b2-3);
    xxsize=$(echo $LINE | cut -b55-66 | sed 's/@//g');
    if [ "$xxsize" = "][" ] ; then
      xxsize=$(echo $LINE | cut -b64-75 | sed 's/@//g');
    fi
    xxtype=$(echo $LINE | cut -b21-31 );
    xxtype2=$(echo $LINE | cut -b32-32 );
    xxuuid=$(echo $LINE | cut -b121-158 );
    if [ "$xxtype2" != "]" ] ; then
      xxtype=$(echo $LINE | cut -b21-51 );
      xxuuid=$(hdparm -i /dev/$xxdev 2>/dev/null | grep SerialNo | sed -e 's/.*SerialNo=//' -e 's/ //g' )
    fi
    pad="";
    for a in $( eval echo {${#xxsize}..10} ) ; do pad="$pad"_ ; done
    if [ "$xxdev2" = "dm" ]; then
      xxtype="LVM2_"$xxtype;
    fi
    if [ "$xxtype2" != "]" ]; then
      disklist="$disklist $(printf "%s %s%s--%s-%s off" $xxdev  $pad $xxsize $xxtype $xxuuid)";
    fi
    partlist="$partlist $(printf "%s %s%s--%s-%s off" $xxdev  $pad $xxsize $xxtype $xxuuid)";
    if [ "$xxtype2" = "]" ] ; then
      partonly="$partonly $(printf "%s %s%s--%s-%s off" $xxdev  $pad $xxsize $xxtype $xxuuid)";
    fi
  done </tmp/sysinfo2
  partonly=$(echo $partonly | sed 's/@//g')
  partlist=$(echo $partlist | sed 's/@//g')
  disklist=$(echo $disklist | sed 's/@//g')
  if [ -z "$partonly" ] ; then
    partonly="none no_partitions off";
  fi
  if [ -z "$partlist" ] ; then
    partlist="none no_partitions off";
  fi
  if [ -z "$disklist" ] ; then
    disklist="none no_disks off";
  fi
}

f_partdiskinfo()
{
  echo "Additional hdparm info on disk to confirm it as source" >/tmp/diskinfo
  if [ "$1" != "/dev/" ] ; then
    hdparm -i $1 >>/tmp/diskinfo 2>/dev/null
    printf "\nblkid info:\n" >> /tmp/diskinfo
    blkid $1* >> /tmp/diskinfo
    sed -e 's/  //g' /tmp/diskinfo | fold -w 72 -s >/tmp/diskinfo2
    f_textbox "$2" /tmp/diskinfo2
  else
    dialog --timeout 10 --msgbox "No Selection Made?\nUse SPACEBAR to Select\n(10 second timeout)" 0 0
  fi
}

getsize()
{
  grep $1 </proc/partitions | head -n 1 |awk '{print $3}'
}

f_toggle_disklist()
{
  if [ "$disklist" = "$partlist" ]; then
    part_info
  else
    disklist=$partlist
  fi
}
