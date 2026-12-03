# Building Tasmota for the badge

Official Tasmota has neither I2S audio nor the NFC reader, so it has to be
compiled with [TasmoCompiler](https://github.com/benzino77/tasmocompiler).
There are two ready-made configurations:

- [`tasmocompiler-payload-lvgl.json`](tasmocompiler-payload-lvgl.json): **with
  LVGL**, for the graphical status screen. Recommended (about 2.3 MB);
- [`tasmocompiler-payload-no-lvgl.json`](tasmocompiler-payload-no-lvgl.json):
  **without LVGL**, lighter (about 1.7 MB), text-only status screen.

Apart from LVGL they're the same: audio, NFC, display, Berry and microSD are
in both, while webcam, Matter, Zigbee and BLE are left out to make room. Both
have been tested on the badge.

`user_config_override.h` and `platformio_override.ini` are the same settings
(without LVGL) for building directly with PlatformIO.

## Compiling

```bash
docker run -d --name tasmocompiler -p 3000:3000 benzino77/tasmocompiler
curl http://localhost:3000/api/v1/clonerepo
curl -X POST -H 'Content-Type: application/json' \
     --data-binary @tasmocompiler-payload-lvgl.json \
     http://localhost:3000/api/v1/compile
```

The firmware is then at `http://localhost:3000/download/tasmota32s3.bin`.

Two gotchas:

- **keep TasmoCompiler's web page open** while the build runs: the server
  sends its output to the browser, and if nobody is connected the process
  crashes;
- **use the JSON, not the web UI**: TasmoCompiler sets up the ESP32-S3 with
  quad PSRAM, while the badge has octal PSRAM, and the UI can't change that.
  The JSON forces the right board, `esp32s3-qio_opi`.

If the build ends up `FAILED` while downloading the *safeboot*, don't worry:
only the image for flashing over USB is missing, the firmware for the web
update is there anyway.

## Installing

From Tasmota's web page, *Firmware Upgrade > Upgrade by file upload*.
Settings and files are kept. On a blank badge, install the official Tasmota,
`qio_opi` variant, first, then update it this way.

To check it worked: `Status 2` shows `TasmoCompiler-esp32s3`, and `I2SGain`
answers with a number instead of `Unknown`.
