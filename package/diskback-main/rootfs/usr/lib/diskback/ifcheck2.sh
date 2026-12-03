#!/bin/bash
# Check Ethernet links and request a DHCP lease for the first usable interface.
# Based on the original interface checker by Daniel Selans.

backtitle="NIC Interface Checker for dbak"
dhcp_script="${BASH_SOURCE[0]%/*}/udhcpc.sh"
devices=("$@")
if [ "${#devices[@]}" -eq 0 ]; then
  mapfile -t devices < <(awk -F: '$1 ~ /^[[:space:]]*(eth|en)/ {gsub(/[[:space:]]/, "", $1); print $1}' /proc/net/dev)
fi
if [ "${#devices[@]}" -eq 0 ]; then
  dialog --backtitle "$backtitle" --sleep 3 --infobox "No Ethernet device found." 5 65
  exit 1
fi

fallback=
for device in "${devices[@]}"; do
  [ -d "/sys/class/net/$device" ] || continue

  # Some devices need a PCI reset after a warm reboot from Windows.
  reset="/sys/class/net/$device/device/reset"
  if [ -w "$reset" ]; then
    printf '1\n' 2>/dev/null >"$reset" || :
  fi
  ifconfig "$device" up 2>/dev/null || continue
  dialog --backtitle "$backtitle" --sleep 3 --infobox "Checking $device for an active link." 5 65
  if ! ethtool "$device" 2>/dev/null | grep -q 'Link detected: yes'; then
    continue
  fi

  : "${fallback:=$device}"
  dialog --backtitle "$backtitle" --infobox "Requesting a DHCP address on $device..." 5 65
  if udhcpc -n -t 8 -T 5 -i "$device" -s "$dhcp_script" >/dev/null 2>&1; then
    printf '%s\n' "$device" >/tmp/device
    exit 0
  fi
done

printf '%s\n' "${fallback:-${devices[0]}}" >/tmp/device
dialog --backtitle "$backtitle" --sleep 3 --infobox "No IPv4 address acquired. Use Set IP Address to configure the network." 6 70
exit 1
