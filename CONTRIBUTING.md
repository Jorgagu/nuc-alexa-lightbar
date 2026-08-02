# Contributing

Thanks for wanting to help. This project reverse-engineers the Intel NUC "Alexa"
light bar (an ITE 8291 USB controller) so it can be driven from Linux. The most
useful contributions are **more supported devices** and **more mapped effects**.

## Reporting a device that works (or doesn't)

Different NUC models may ship different USB ids or ITE revisions. If you have a
NUC laptop with a light bar, please open an issue with:

- `lsusb` output, and specifically `lsusb -v -d 048d:` (or whatever the ITE
  vendor id is on your unit)
- your model (DMI): `cat /sys/class/dmi/id/product_name /sys/class/dmi/id/board_name`
- whether `python3 lightbar.py red` lights the bar
- the kernel and distro

If your controller is a different USB id, add it to the top of `lightbar.py`
(`VID`, `PID`, `BCD`) and send a PR, or drop the ids in the issue and we will.

## Mapping new effects / colours

The firmware exposes built-in effects via command `0x08`. Known effect bytes are
in `lightbar.py` (`EFFECTS`). To discover more on your unit, scan the effect
byte and note what shows:

```bash
python3 - <<'PY'
import usb.core, time
d = usb.core.find(idVendor=0x048d, idProduct=0x6009)
for cfg in d:
    for i in cfg:
        try:
            if d.is_kernel_driver_active(i.bInterfaceNumber):
                d.detach_kernel_driver(i.bInterfaceNumber)
        except Exception: pass
for n in range(0x01, 0x20):
    d.ctrl_transfer(0x21, 0x09, 0x0200, 1,
                    bytes([0x08, 0x02, n, 0x03, 0x32, 0x01, 0x00, 0x00]) + bytes(0))
    print(f"effect 0x{n:02x} -- colour? stays or one-shot?")
    time.sleep(3)
PY
```

Record which bytes give stable colours vs one-shot animations, and add the good
ones to the `EFFECTS` table (and the README table). Note: arbitrary RGB via the
palette command (`0x14`) is ignored by this firmware, so colours are whatever the
effect bakes in.

## Protocol reference

- Transport: HID **OUTPUT reports** via
  `ctrl_transfer(0x21, 0x09, 0x0200, 1, data)` (interface 1, report type OUTPUT,
  report id 0). Feature reports are silently ignored, which is the trap most
  people hit.
- `08 02 <effect> <speed> <light> <colorIndex> <dir> <save>` selects an effect.
- `09 02 <level>` sets brightness (0x00 to 0x32).
- The 8-byte control-report structure follows
  [`ite8291r3-ctl`](https://github.com/pobrn/ite8291r3-ctl); this project adapts
  it to the NUC light bar.

## Development

- Keep `lightbar.py` dependency-light (Python 3 + `pyusb` only).
- Test on real hardware before opening a PR, and say which model you tested on.
- The Claude Code hook (`claude-lightbar-hook.sh`) must stay non-blocking and
  fail silently: it runs on every Claude event and must never delay or break a
  session. Preserve the multi-session reference counting.
- No em dashes in code, comments, or docs.

## Pull requests

- One focused change per PR, with a short description of what you tested.
- For new devices/effects, include the raw evidence (lsusb, scan results) in the
  PR description so it can be verified.

By contributing you agree your work is licensed under the project's MIT license.
