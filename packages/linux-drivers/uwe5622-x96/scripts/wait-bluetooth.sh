#!/bin/sh
i=0
while [ "$i" -lt 40 ]; do
    if btmgmt info 2>/dev/null | grep -Eq '^hci[0-9]+:'; then
        echo "Bluetooth controller registered"
        exit 0
    fi
    sleep 1
    i=$((i + 1))
done
echo "Bluetooth controller did not register" >&2
exit 1
