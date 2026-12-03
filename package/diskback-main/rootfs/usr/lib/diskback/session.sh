# SPDX-License-Identifier: GPL-2.0-or-later

# Arguments are the FTP server, image, credentials, IP or dhcp, FTP directory,
# network interface and power action, in that order.
dbak_session_init()
{
  local name file

  projectname="dbak"
  projectlongname="Disk Imaging Backup with Linux"
  author=""
  year="2026"
  backtitle="$projectname $author $year"
  : "${DIALOG=dialog}" "${DIALOG_OK=0}" "${DIALOG_CANCEL=1}" "${DIALOG_ESC=255}"

  PATH=$PATH:$(pwd)
  export PATH
  setterm -blank 60

  ncftpopt=' -o useHELP_SITE=0'
  ncftpstat=/tmp/ncftpstatus.out
  progout=/tmp/progress.out
  pcnt=0

  xreboot=No
  xpower=No
  if [[ -n ${7-} ]]; then
    if [[ $7 == poweroff ]]; then
      xpower=Yes
    else
      xreboot=Yes
    fi
  fi

  requested_device=${6-}
  requested_ip=${4-}
  network_initialized=no
  device=
  ipaddress=
  server=${1-}
  netimagename=${2-}
  useridpass=${3-}
  ftppath=${5:-img}
  netzip=Zstd
  declare -gA local_compression_levels=([Zstd]=3 [XZ]=3)
  declare -gA net_compression_levels=([Zstd]=3 [XZ]=3)
  f_userpass

  if [[ ! -d /mnt/local ]]; then
    mkdir -p /mnt/local
    dialog --timeout 10 --msgbox "Needs /mnt/local directory\n(10 second timeout)" 0 0
  fi

  dbak_tempfiles=()
  for name in main power netmenu device ip ftp netname netzip netback netrest \
    localmenu localpath localdrive localname localsplit localzip localback localrest btrfslog \
    clonemenu clonesource clonetarget utilmenu hdparm utilzero ddres ddressource ddrestarget \
    ddoptadd udpoption localmount mountlog ntpserver dmesg; do
    file=/tmp/test$name$$
    export "tempfile$name=$file"
    dbak_tempfiles+=("$file")
  done
}

dbak_session_cleanup()
{
  rm -f -- "${dbak_tempfiles[@]}"
  touch /tmp/out /tmp/zeroout
}
