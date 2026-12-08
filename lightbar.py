#!/usr/bin/env python3
"""
Control the Intel NUC M15 "Alexa" light bar from Linux.

The light bar is an ITE 8291 USB HID controller (USB id 048d:6009, bcdDevice
0.03). Intel ships it as Alexa-only ("cannot be repurposed"), but the protocol
was reverse-engineered from Intel's NUC Software Studio + the UniwillService:
control commands are HID OUTPUT reports (HidD_SetOutputReport) on interface 1,
command 0x08 selects a built-in effect, command 0x09 sets brightness.

The firmware colours are fixed (Alexa states); the RGB palette command is
ignored, but the built-in effects work. Effect 0x07 is a solid static red.

Usage:
  lightbar.py                 # default: static red
  lightbar.py <effect|hex>    # e.g. rainbow, red, 0x05
  lightbar.py off
  lightbar.py --brightness N <effect>
  lightbar.py --list
"""
import sys

import usb.core
import usb.util

VID, PID, BCD = 0x048D, 0x6009, 0x0003
IFACE = 1

# Built-in effects (the 0x08 command "effect" byte). Colours are firmware-fixed.
EFFECTS = {
    "off": None,
    "red": 0x07, "static-red": 0x07,   # solid red, stays on
    "warning": 0x0D,                    # blinking alert
    "bluegreen": 0x02, "idle": 0x02,    # Alexa idle look (soft blue+green breathing)
    "breathing": 0x02, "wave": 0x03, "random": 0x04, "rainbow": 0x05,
    "ripple": 0x06, "marquee": 0x09, "raindrop": 0x0A, "aurora": 0x0E,
    "fireworks": 0x11,
}


def _send(dev, data):
    b = bytes(data)
    b = b + bytes(max(0, 8 - len(b)))
    # SET_REPORT, report type OUTPUT (0x02) << 8 | report id 0, on interface 1
    dev.ctrl_transfer(0x21, 0x09, 0x0200, IFACE, b)


def _open(retries=8, delay=0.5):
    import time
    dev = None
    for _ in range(retries):  # USB may take a moment to re-enumerate on resume
        dev = usb.core.find(idVendor=VID, idProduct=PID)
        if dev is not None:
            break
        time.sleep(delay)
    if dev is None:
        sys.exit(f"lightbar: ITE 8291 ({VID:04x}:{PID:04x}) not found")
    for cfg in dev:
        for intf in cfg:
            try:
                if dev.is_kernel_driver_active(intf.bInterfaceNumber):
                    dev.detach_kernel_driver(intf.bInterfaceNumber)
            except usb.core.USBError:
                pass
    return dev


def set_effect(dev, effect, brightness=0x32):
    if effect is None:  # off
        _send(dev, [0x08, 0x01, 0, 0, 0, 0, 0, 0])
        _send(dev, [0x09, 0x02, 0, 0, 0, 0, 0, 0])
        return
    # 08 [ctrl=2][effect][speed=0][light][colorindex=0][dir=0][save=1]
    _send(dev, [0x08, 0x02, effect, 0x00, brightness & 0xFF, 0x00, 0x00, 0x01])
    _send(dev, [0x09, 0x02, brightness & 0xFF, 0, 0, 0, 0, 0])


def main():
    args = sys.argv[1:]
    if "--list" in args:
        print("effects:", ", ".join(k for k in EFFECTS))
        return
    brightness = 0x32
    if "--brightness" in args:
        i = args.index("--brightness")
        brightness = int(args[i + 1])
        del args[i:i + 2]
    what = args[0] if args else "red"

    if what in EFFECTS:
        effect = EFFECTS[what]
    else:
        effect = int(what, 0)  # accept 7 / 0x07

    dev = _open()
    set_effect(dev, effect, brightness)
    print(f"lightbar: {what}"
          + ("" if effect is None else f" (effect 0x{effect:02x}, brightness {brightness})"))


if __name__ == "__main__":
    main()
