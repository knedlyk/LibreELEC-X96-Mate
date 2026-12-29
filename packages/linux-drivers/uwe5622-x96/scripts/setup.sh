#!/bin/sh
set -eu
cfg=/storage/.config/x96-mate
mkdir -p "$cfg" /storage/.config/iwd

# Retain other iwd settings while ensuring the default interface is preserved.
conf=/storage/.config/iwd/main.conf
if [ ! -f "$conf" ]; then
    printf '[DriverQuirks]\nDefaultInterface=*\n' > "$conf"
else
    tmp=$(mktemp /storage/.config/iwd/main.conf.XXXXXX)
    awk '
      /^[[:space:]]*\[DriverQuirks\][[:space:]]*$/ {
          inside=1; found=1
          print
          print "DefaultInterface=*"
          next
      }
      /^[[:space:]]*\[/ { inside=0 }
      inside && /^[[:space:]]*DefaultInterface[[:space:]]*=/ { next }
      { print }
      END { if (!found) print "\n[DriverQuirks]\nDefaultInterface=*" }
    ' "$conf" > "$tmp"
    if cmp -s "$conf" "$tmp"; then
        rm -f "$tmp"
    else
        mv -f "$tmp" "$conf"
    fi
fi

# Backup copies only. Never load modules or firmware from these copies.
copy_backup() {
    src="$1"
    dst="$2"
    [ -f "$src" ] || return 0
    mkdir -p "$(dirname "$dst")" || return 1
    if ! cmp -s "$src" "$dst"; then
        cp -p "$src" "$dst.tmp" || return 1
        mv -f "$dst.tmp" "$dst" || return 1
    fi
}

backup_payload() {
    base=/usr/lib/kernel-overlays/base/lib
    release=$(uname -r)
    for f in "$base/modules/$release/extra/x96-mate/"*.ko*; do
        [ -f "$f" ] || continue
        copy_backup "$f" "$cfg/modules/$release/${f##*/}" || return 1
    done
    for name in wcnmodem.bin wifi_2355b001_1ant.ini bt_configure_pskey.ini bt_configure_rf.ini; do
        copy_backup "$base/firmware/$name" "$cfg/firmware/$name" || return 1
    done
    for f in /usr/libexec/x96-mate/*.sh; do
        copy_backup "$f" "$cfg/scripts/${f##*/}" || return 1
    done
    for f in /usr/lib/systemd/system/x96mate-*.service /usr/lib/systemd/system/x96mate-*.timer; do
        copy_backup "$f" "$cfg/services/${f##*/}" || return 1
    done
    copy_backup /usr/lib/systemd/system/iwd.service.d/90-x96mate.conf "$cfg/services/iwd.service.d/90-x96mate.conf" || return 1
    copy_backup /usr/bin/hciattach_opi-x96 "$cfg/bluetooth/hciattach_opi-x96" || return 1
    copy_backup /etc/os-release "$cfg/image-release" || return 1
}

if ! backup_payload; then
    echo "Warning: X96 Mate backup copy could not be completed" >&2
fi
