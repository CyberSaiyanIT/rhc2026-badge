# Badge extras

Other things to do with the badge once the camp is over.

## ESPHome and Tasmota

ESPHome and Tasmota are two firmwares widely used for home automation
devices.

- **Tasmota** is "monolithic": the firmware already contains every driver and
  you pick the ones you need at runtime, usually with a template. It's not a
  great fit for this badge: some parts aren't supported, so it needs a custom
  build and a few scripts.
- **ESPHome** is the opposite: you compile a firmware made for your hardware.
  The easiest way is the official Docker image, which gives you a web
  dashboard that can also flash the badge straight from the browser.

Both have been tested on the badge. If you don't have a preference, start with
ESPHome.

| | [ESPHome](esphome/) | [Tasmota](tasmota/) |
|---|---|---|
| Configuration | YAML file, recompile on every change | from the web console, on the fly |
| Display, LEDs, buttons, microSD, battery | yes | yes |
| NFC reader | yes, reads tag UIDs | detected, reading tags not tested yet |
| Speaker | yes | yes |
| Headphones | see [HARDWARE.md](HARDWARE.md#headphones) | see [HARDWARE.md](HARDWARE.md#headphones) |

Pinout and hardware notes, valid for any firmware: [HARDWARE.md](HARDWARE.md).

## Before flashing: make a backup

Both **overwrite the whole badge firmware**, including the original
firmware's key and your badge-id. Dump the whole flash first, for example
with:

```bash
esptool read-flash 0x0 0x1000000 backup-badge.bin
```

To go back:

```bash
# your badge exactly as it was, key and badge-id included
esptool write-flash 0x0 backup-badge.bin

# or the official firmware, also a full 16 MiB image
curl -O https://badge.romhack.io/firmware/firmware.bin
esptool write-flash 0x0 firmware.bin
```
