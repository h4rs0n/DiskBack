#!/bin/bash
disks=$(lsblk -A -dno NAME,SIZE,MODEL | grep -v ram | awk '{name="/dev/"$1; size=$2; $1=$2=""; model=$0; print name " \"" size model "\""}')
options=()
while read -r name desc; do
    # Strip extra quotes for a cleaner display
    clean_desc=$(echo "$desc" | sed 's/"//g' | xargs)
    options+=("$name" "$clean_desc")
done <<< "$disks"
selected=$(dialog --stdout --title "Selection to clear ext partitions with fstrim" \
                 --menu "New process to clear partitions without doing more writing to Disk\nSelect a disk for processing:" 15 70 5 \
                 "${options[@]}")
clear
if [ -n "$selected" ]; then
    echo "You selected: $selected"
else
    echo "No disk was selected."
    exit 1
fi
if ! blkid "$selected" > /dev/null 2>&1; then
    echo "ERROR: ${selected} not found"
    blkid
    exit 1
fi

# Get only ext partitions on the target disk
parts=$(blkid "${selected}"* | grep 'TYPE="ext' | cut -f1 -d:)

if [ -z "$parts" ]; then
    echo "No ext partitions found on /dev/$selected"
    exit 1
fi

echo "=== Target disk: ${selected} ==="
echo "=== ext partitions found: ==="
echo "$parts"
echo

echo "=== Mounting ==="
declare -a mounted=()
for dev in $parts; 
do
#   name=$(echo "$dev" | sed 's|/dev/||')
    name=${dev//\/dev\//}
    mnt="/$name"
    mounted+=("$dev")
done
dialog --title "Zerofree" \
--yesno "Run zerofree on ext2/ext3/ext4 partitions?\nTake time to run\nBut zerofree only writes to none already zero blocks\n" 10 65
response=$?
if [ $response -eq 0 ]; then
    clear
    echo "Proceeding running zerofree on ext partitions..."
	echo "=== zerofree ==="
	for dev in "${mounted[@]}"; do
		echo "  zerofree: $dev"
		zerofree -v "$dev"
	done
else
    echo "Aborted by user."
    exit 1
fi
echo "Script finished successfully."
echo "=== Done ==="
