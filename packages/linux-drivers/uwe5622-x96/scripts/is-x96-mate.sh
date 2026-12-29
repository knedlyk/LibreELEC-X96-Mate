#!/bin/sh
[ -r /sys/firmware/devicetree/base/compatible ] || exit 1
tr '\000' '\n' < /sys/firmware/devicetree/base/compatible | grep -Fxq 'hechuang,x96-mate'
