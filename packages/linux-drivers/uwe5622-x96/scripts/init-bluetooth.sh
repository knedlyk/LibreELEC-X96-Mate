#!/bin/sh
set -eu
umask 077
cfg=/storage/.config/x96-mate/bluetooth
addr="$cfg/addr_bt"
mkdir -p "$cfg" /run/x96

valid_addr() {
    grep -Eq '^([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$' "$1"
}

# Preserve the existing device address, including the previous manual setup.
if [ ! -s "$addr" ]; then
    if [ -f /storage/x96-bt/addr_bt ] && valid_addr /storage/x96-bt/addr_bt; then
        cp /storage/x96-bt/addr_bt "$addr"
    else
        serial=""
        if [ -r /sys/firmware/devicetree/base/serial-number ]; then
            serial=$(tr -d '\000' < /sys/firmware/devicetree/base/serial-number)
        fi
        if [ -z "$serial" ]; then
            serial=$(cat /proc/sys/kernel/random/uuid)
        fi
        suffix=$(printf 'x96-bt:%s' "$serial" | sha256sum | cut -c1-10 | sed 's/../&:/g;s/:$//')
        printf '02:%s\n' "$suffix" > "$addr"
    fi
fi
if ! valid_addr "$addr"; then
    echo "Invalid Bluetooth address in $addr" >&2
    exit 1
fi
chmod 600 "$addr"
ln -sfn "$addr" /run/x96/addr_bt

modprobe rfkill
modprobe hci_uart
modprobe sprdbt_tty
rfkill unblock bluetooth

i=0
while [ ! -c /dev/ttyBT0 ] && [ "$i" -lt 10 ]; do
    sleep 1
    i=$((i + 1))
done
test -c /dev/ttyBT0
