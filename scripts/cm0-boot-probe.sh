#!/bin/sh
# Shows how a CardputerZero starts, for the plan of an SD card image. It only reads: it writes no file, changes no setting and never opens
# a watchdog, as opening one starts it. It leaves out the serial number, the name and the addresses of the device. The IDs of the card's
# partitions are in it.
#
#     adb push scripts/cm0-boot-probe.sh /var/tmp/ && adb shell sh /var/tmp/cm0-boot-probe.sh
#
# As root it sees everything. Without root some lines say that they can't be read.
set -u

title() { printf '\n== %s\n' "$1"; }

# Shows a file of text, or says why not. The device tree has a zero byte after each of its texts.
show() {
  if [ ! -e "$1" ]; then
    echo "$1: It isn't there."
  elif [ ! -r "$1" ]; then
    echo "$1: Only root may read it."
  else
    echo "$1:"
    tr '\000' ' ' <"$1" | sed 's/^/  /'
    echo
  fi
}

# A number of the device tree, which has four bytes with the largest first.
show_number() {
  if [ -r "$1" ]; then
    echo "$1: $(od -An -tu1 -N4 "$1" | awk '{ print (($1 * 256 + $2) * 256 + $3) * 256 + $4 }')"
  else
    echo "$1: It isn't there."
  fi
}

run() {
  if command -v "$1" >/dev/null 2>&1; then
    echo "\$ $*"
    "$@" 2>&1 | sed 's/^/  /'
  else
    echo "$1: It isn't installed."
  fi
}

boot=/boot/firmware
tree=/proc/device-tree

title "Board"
show $tree/model
show $tree/compatible
grep -E '^(Revision|Model)' /proc/cpuinfo

title "System"
run uname -srm
grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release
run dpkg-query -W -f '${Package} ${Version}\n' applaunch qubix-os raspi-firmware

title "Memory"
grep -E '^(MemTotal|MemAvailable|SwapTotal|CmaTotal)' /proc/meminfo
show /proc/swaps

title "Storage"
run lsblk -o NAME,SIZE,RO,TYPE,PTTYPE,PARTTYPE,PARTUUID,PARTLABEL,FSTYPE,MOUNTPOINTS
run df -hT / $boot /tmp /var/cache
run findmnt -no SOURCE,FSTYPE,OPTIONS /

title "Files of the Start"
run ls -l $boot
show $boot/config.txt
show $boot/cmdline.txt
show $boot/autoboot.txt
show $boot/tryboot.txt

title "How the Firmware Started This Time"
# A Compute Module 0 has no bootloader in an EEPROM, so several of these may be missing. That is what this looks for.
for name in partition tryboot boot-mode rsts signed; do show_number $tree/chosen/bootloader/$name; done
run vcgencmd version
run vcgencmd bootloader_version
run vcgencmd get_config int
run vcgencmd get_throttled

title "Watchdog"
ls -l /dev/watchdog* 2>/dev/null || echo "There is no /dev/watchdog."
for dog in /sys/class/watchdog/watchdog*; do
  if [ ! -d "$dog" ]; then continue; fi
  for name in identity state timeout max_timeout nowayout bootstatus; do
    if [ -r "$dog/$name" ]; then echo "$dog/$name: $(cat "$dog/$name")"; fi
  done
done
run systemctl show -p RuntimeWatchdogUSec -p RebootWatchdogUSec -p WatchdogDevice
