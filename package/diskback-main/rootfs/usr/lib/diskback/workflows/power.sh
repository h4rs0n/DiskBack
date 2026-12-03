# SPDX-License-Identifier: GPL-2.0-or-later

f_power_menu()
{
  while $DIALOG --backtitle "$backtitle" --title "POWER OPTIONS" --cancel-label "Back" \
    --menu "Choose a power action:" 0 0 0 \
    "Reboot Now" "Restart the machine" \
    "Power Off Now" "Shut down the machine" \
    "Reboot After Operation" "Toggle automatic reboot ($xreboot)" \
    "Power Off After Operation" "Toggle automatic shutdown ($xpower)" \
    2> "$tempfilepower"
  do
    case $(cat "$tempfilepower") in
      "Reboot Now") reboot; return;;
      "Power Off Now") poweroff; return;;
      "Reboot After Operation") f_toggle_reboot;;
      "Power Off After Operation") f_toggle_poweroff;;
    esac
  done
}

restartcheck()
{
  if [ "$xreboot" = "Yes" ] ; then
    $DIALOG --sleep 10 --infobox "Rebooting" 0 0
    reboot
  fi
  if [ "$xpower" = "Yes" ] ; then
    $DIALOG --sleep 10 --infobox "Powering Off" 0 0
    poweroff
  fi
}

f_toggle_reboot()
{
  if [ "$xreboot" = "Yes" ] ; then
    xreboot="No"
  else
    xpower="No"
    xreboot="Yes"
  fi
}

f_toggle_poweroff()
{
  if [ "$xpower" = "Yes" ] ; then
    xpower="No"
  else
    xreboot="No"
    xpower="Yes"
  fi
}
