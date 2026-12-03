# ESPHome on the badge

[`romhack-badge.yaml`](romhack-badge.yaml) is a complete ESPHome
configuration: display, LEDs, buttons, battery, microSD, NFC reader and
speaker, all exposed to Home Assistant. Tested on the badge with ESPHome
2026.11.1; it needs at least 2026.9.

Before flashing, **make a backup**: see [`../README.md`](../README.md).

## Building it

Copy `secrets.yaml.example` to `secrets.yaml` and fill in your Wi-Fi and an
API key you generate yourself (the command is in the file).

The easiest way is the ESPHome dashboard in Docker:

```bash
docker run --rm -p 6052:6052 -v "$PWD":/config ghcr.io/esphome/esphome dashboard /config
```

Then open `http://localhost:6052` in Chrome or Edge: from *Install* you can
flash the badge over USB straight from the browser. After that, updates go
over Wi-Fi.

From the command line:

```bash
docker run --rm -it -v "$PWD":/config --device /dev/ttyACM0 \
  ghcr.io/esphome/esphome run romhack-badge.yaml
```

## What you get in Home Assistant

- *LED* (with a few effects) and *Backlight* lights;
- a sensor for each button, *MicroSD inserted*, *Battery voltage*, *Battery
  level*;
- *Last NFC tag*, with the UID of the last tag read;
- the *Speaker* media player and two buttons, *Test speaker* and *Test
  headphones*, that play a scale;
- the power switches: *Boost 5V*, *LED power*, *Amplifier*, *RFID power*.

The display shows an example page; change it in the lambda of the `display`
block.

## Things to know

**The AW9523B expander isn't in ESPHome core.** It comes from a
[community component](https://github.com/jenscski/esphome-components), and
the buttons, the power rails and the display reset all depend on it. There's
an [open request](https://github.com/esphome/feature-requests/issues/2263) to
make it official.

**Power rails come up at boot, in order**: 5V boost first, then LEDs and NFC
reader. If the display stays black, try commenting out `reset_pin` in the
`display` block, or lowering `data_rate` to `40MHz`.

**The microSD** needs a few ESP-IDF components that ESPHome normally leaves
out: they're already added back in the `esp32:` block (`fatfs`, `sdmmc`,
`esp_driver_sdmmc` and `spiffs`).

**The NFC reader** is always powered, because `rc522_spi` polls it all the
time. It reads tag UIDs, not NDEF data. If you don't need it, set `sw_rfid` to
`ALWAYS_OFF`, comment out `rc522_spi` and save some battery. At the end of the
YAML there's a commented-out diagnostics block that reads the chip's
registers: handy if the reader doesn't answer.

**Audio**: the amplifier turns on by itself when something plays. The speaker
is mono and only plays the right channel. With headsets that have a
microphone nothing comes out: it's a limit of the jack, explained in
[HARDWARE.md](../HARDWARE.md#headphones).

**OTA updates** are encrypted with the same key as the API, which is why
`ota: encryption:` is empty. They haven't been tested on the badge yet.

**Logging** is at `INFO`, because at `DEBUG` it scrolls too fast to read. To
debug one component, raise the global level and lower the others in the
`logger` block.

Every build shows a few warnings (strapping pins, buttons in polling mode,
fallback AP without `captive_portal`): they're expected.
