# NUC Alexa Light Bar for Linux

Control the Intel NUC M15 "Alexa" light bar from Linux, and (optionally) turn it
into a live status indicator for [Claude Code](https://docs.claude.com/en/docs/claude-code).

Intel ships this light bar as Amazon Alexa only and states it "cannot be modified
or repurposed". It never lights on Linux out of the box. This project drives it
directly over USB, with full effect and brightness control, no Alexa involved.

![status: working](https://img.shields.io/badge/light%20bar-working-brightgreen)

## Supported hardware

- **Intel NUC M15 Laptop Kit (LAPRC710 / LAPRC510)**, and likely other NUC laptop
  kits whose light bar is an **ITE 8291 USB controller** (USB id `048d:6009`,
  `bcdDevice 0.03`). Check with `lsusb -d 048d:6009`.

The light bar is NOT the MCHP1930 I2C devices in the DSDT (that path is dead on
Linux), nor the CISD_WMI `AlexaLEDControl` method (returns a firmware error). It
is a separate ITE 8291 USB HID controller that most people mistake for the
keyboard backlight.

## Requirements

- Python 3 and `pyusb`:
  ```bash
  sudo dnf install python3-pyusb      # Fedora
  sudo apt install python3-usb        # Debian/Ubuntu
  ```

## Install

```bash
git clone https://github.com/Jorgagu/nuc-alexa-lightbar.git
cd nuc-alexa-lightbar
sudo ./install.sh          # udev rule -> use it without sudo
python3 lightbar.py red    # should light the bar solid red
```

## Usage

```bash
python3 lightbar.py red         # solid red (stays on)
python3 lightbar.py rainbow     # looping rainbow
python3 lightbar.py breathing   # firmware default colours
python3 lightbar.py off
python3 lightbar.py --brightness 20 rainbow
python3 lightbar.py --list
```

Colours are fixed in firmware (Alexa states); arbitrary RGB is ignored, but the
built-in effects work, each with its own baked colours.

| Effect      | Byte | Notes                                   |
| :---------- | :--- | :-------------------------------------- |
| `red`       | 0x07 | solid static red, stays on              |
| `bluegreen` | 0x02 | Alexa idle look (soft blue+green), alias `idle` |
| `warning`   | 0x0d | blinking alert                          |
| `breathing` | 0x02 | firmware default colours                |
| `wave`      | 0x03 |                                         |
| `random`    | 0x04 |                                         |
| `rainbow`   | 0x05 | looping, all colours                    |
| `ripple`    | 0x06 |                                         |
| `marquee`   | 0x09 |                                         |
| `raindrop`  | 0x0a |                                         |
| `aurora`    | 0x0e | one-shot (flashes once, then stops)     |
| `fireworks` | 0x11 | one-shot                                |

## Claude Code status indicator

Turn the light bar into a live indicator of what Claude Code is doing.

`claude-lightbar-hook.sh` maps Claude states to light-bar effects. Wire it into
`~/.claude/settings.json` by adding these hooks (adjust the path to where you
cloned the repo):

```json
{
  "hooks": {
    "UserPromptSubmit": [
      { "hooks": [ { "type": "command",
        "command": "bash ~/nuc-alexa-lightbar/claude-lightbar-hook.sh working" } ] }
    ],
    "Notification": [
      { "hooks": [ { "type": "command",
        "command": "bash ~/nuc-alexa-lightbar/claude-lightbar-hook.sh attention" } ] }
    ],
    "Stop": [
      { "hooks": [ { "type": "command",
        "command": "bash ~/nuc-alexa-lightbar/claude-lightbar-hook.sh done" } ] }
    ],
    "PostToolUse": [
      { "hooks": [ { "type": "command",
        "command": "bash ~/nuc-alexa-lightbar/claude-lightbar-hook.sh check" } ] }
    ]
  }
}
```

Restart Claude Code so the new hooks load. Then:

| Claude state                         | Hook               | Light bar                       |
| :----------------------------------- | :----------------- | :------------------------------ |
| working / thinking                   | `UserPromptSubmit` | rainbow (looping)               |
| needs your input (permission / idle) | `Notification`     | solid red                       |
| turn finished                        | `Stop`             | aurora flash, then blue+green   |
| a tool errored                       | `PostToolUse`      | warning blink, then back to state |
| nothing running (idle)               | -                  | blue+green (Alexa idle look)    |

The `PostToolUse` hook only reacts when a tool actually fails (it checks the tool
result on stdin for `is_error`); on success it just keeps the working state, no
light write. `done` fires the finished-cue flash only when the last active
session ends (so it does not interrupt another session that is still working).

### Multiple Claude sessions at once

The light bar is a single shared resource, so several concurrent sessions would
otherwise fight over it ("last write wins"). The hook handles this with
**reference counting**: each session drops a marker file keyed by its
`session_id` (passed by Claude Code on the hook's stdin), and the bar shows the
**aggregate** state:

- any session needs attention -> **red**
- else any session is working -> **rainbow**
- else -> **blue+green** (the idle look; set `IDLE=off` in the hook for a dark rest)

So the bar returns to blue+green only when every session is idle, and red always
wins so an attention request is never hidden by another session's activity.
Markers from crashed sessions are pruned after 2 hours. State lives in
`/tmp/claude-lightbar` (a fixed path so the boot/resume service can read it too).

Tweak the effects to taste by editing `claude-lightbar-hook.sh` (the `IDLE`
variable at the top sets the resting state).

## Boot / resume: keep the state across suspend

The light bar resets on suspend, and its state would otherwise be lost on resume.
This service re-applies the **aggregate** Claude state on boot and after resume,
so a session that was working (rainbow) or waiting (red) when the machine slept is
restored, not clobbered. If nothing is running it falls back to the idle look:

```bash
sed "s#%h#$HOME#" systemd/nuc-lightbar.service | sudo tee /etc/systemd/system/nuc-lightbar.service
sudo systemctl enable --now nuc-lightbar.service
```

It runs `claude-lightbar-hook.sh restore` (which reads the shared state and applies
red / rainbow / idle accordingly). `lightbar.py` retries for a few seconds so a
slow USB re-enumeration on resume does not drop the update.

## How it works

Reverse-engineered from Intel's NUC Software Studio and the separate
`UniwillService` (a .NET service inside an Inno Setup installer). Two details
unlock it:

1. Commands are HID **OUTPUT reports** (`HidD_SetOutputReport`), not feature
   reports, sent on USB interface 1:
   `ctrl_transfer(0x21, 0x09, 0x0200, 1, data)`.
2. Command `0x08` selects a built-in effect:
   `08 02 <effect> <speed> <light> <colorIndex> <dir> <save>`.
   Command `0x09 02 <level>` sets brightness.

The 8-byte control reports and the effect/brightness command structure match the
[`ite8291r3-ctl`](https://github.com/pobrn/ite8291r3-ctl) protocol; this project
adapts it (OUTPUT reports + the fixed-colour effect bytes) to the NUC light bar.

## Disclaimer

This talks to your hardware over USB using a reverse-engineered protocol. It only
sends the documented light-bar effect/brightness commands, but use at your own
risk. Not affiliated with or endorsed by Intel or Amazon.

## License

MIT. See [LICENSE](LICENSE).
