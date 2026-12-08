#!/usr/bin/env bash
# Install the udev rule so the light bar is usable without sudo.
# Run: sudo ./install.sh
set -e
here="$(cd "$(dirname "$0")" && pwd)"

rm -f /etc/udev/rules.d/99-nuc-lightbar.rules
cp "$here/udev/70-nuc-lightbar.rules" /etc/udev/rules.d/70-nuc-lightbar.rules
udevadm control --reload
udevadm trigger --action=add --subsystem-match=usb \
        --attr-match=idVendor=048d --attr-match=idProduct=6009 || true
echo "udev rule installed. Test without sudo:  python3 $here/lightbar.py red"
