# Tasmota on the badge

⚠️ Some parts of the badge aren't supported by Tasmota out of the box: it
needs a custom build and a few Berry scripts. Unless you have a reason to
prefer Tasmota, start with [ESPHome](../esphome/). ⚠️

That said, it works: LEDs, buttons, display, audio from the speaker, microSD
and battery. The NFC reader is detected, but reading tags hasn't been tested
yet. Neither has the BOOT button.

Two words that are easy to mix up here:

- the **display** is the hardware: the ILI9341 panel, driven by Tasmota's
  uDisplay through `display.ini`;
- the **status screen** is optional: a script that draws IP, Wi-Fi, battery
  and so on on the display. There are two versions, one **with LVGL**
  (graphics) and one **without LVGL** (text only).

## What's here

- [`romhack-badge-template.json`](romhack-badge-template.json): the GPIO template;
- [`aw9523.be`](aw9523.be): driver for the expander (buttons, power rails, display reset, microSD);
- [`es8156.be`](es8156.be): sets up the audio DAC, which Tasmota can't do on its own;
- [`autoexec.be`](autoexec.be): runs at boot and loads everything else;
- [`display.ini`](display.ini): the display descriptor;
- [`status-lvgl.be`](status-lvgl.be): the status screen with LVGL (optional);
- [`status-no-lvgl.be`](status-no-lvgl.be): the status screen without LVGL, text only (optional);
- [`build/`](build/): the configuration to compile the firmware, with or without LVGL.

## Installing

First of all, **make a backup** of the flash: see [`../README.md`](../README.md).

1. **The firmware.** The official one has neither audio nor the NFC reader:
   compile it with TasmoCompiler as explained in [`build/`](build/), with
   LVGL (recommended) or without. On a blank badge, install the official
   Tasmota for ESP32-S3, `qio_opi` variant, first, then update it with your
   build (*Firmware Upgrade*).
2. **The template.** In *Configuration > Configure Template* paste the
   content of `romhack-badge-template.json`, save and activate it.
3. **The files.** From *Consoles > Manage File system*, on the FlashFS,
   upload `autoexec.be`, `aw9523.be`, `display.ini`, `es8156.be` and, if you
   want the status screen, `status-lvgl.be` and `status-no-lvgl.be`.
   `autoexec.be` loads the LVGL one if your build has LVGL, the other one
   otherwise.
4. **Once**, in the console, one command at a time:

   ```
   DisplayModel 17
   I2SConfig {"Tx":{"SlotConfig":2,"Gain":80}}
   Pixels 22
   SetOption146 1
   Restart 1
   ```

   `DisplayModel 17` restarts the badge: wait for it to come back before the
   next command, and don't put it in a `Backlog`.

After the restart you should see the status screen with the badge's IP. For
a quick test:

```
Backlog Power1 on; Color 0000FF
I2SRtttl test:d=8,o=5,b=160:c,e,g,c6
```

Blue LEDs and four notes from the speaker.

## Using it

- `Power1` is the LEDs, `Power2` is the display (its backlight);
  `DisplayDimmer` sets the display brightness.
- Buttons come in as `Badge#Key=<n>` events, for rules. `n` is the expander
  pin: 0 = B, 1 = PLAY, 2 = RIGHT, 3 = DOWN, 5 = LEFT, 6 = UP, 8 = PREV,
  9 = A. For example:

  ```
  Rule1 ON Badge#Key=0 DO Power1 TOGGLE ENDON
  Rule1 1
  ```

- From the Berry console: `badge.keys()`, `badge.sd_present()`,
  `badge.amp(true)`, `codec.volume(80)`, `codec.mute(true)`,
  `status_screen.stop()` / `status_screen.start()`.
- After a power cycle the badge **restarts once by itself**, about thirty
  seconds after power-on. That's on purpose: see below.

## Notes

**The restart at power-on.** The display and the NFC reader depend on the
expander, but their drivers start before the scripts. After a normal restart
that's fine, because the expander remembers its state; after a power cycle it
starts from scratch. So when the badge powers up from off, `autoexec.be` sets
up the expander and restarts once.

**The display.** `display.ini` starts from Tasmota's ILI9341 descriptor, with
the reset disabled (`aw9523.be` handles it), the clock at 40 MHz and the right
orientation for the badge (MADCTL `0xE8`). Two things to know: `DisplayRotate`
doesn't work, the orientation can only be set in the descriptor; and
`DisplayText` colors are decimal RGB565 (red `63488`, white `65535`).

**Audio.** Save the gain with `I2SConfig`: set with `I2SGain` it goes back to
10 (almost silent) after a restart. The amplifier turns on by itself when
something plays. For headphones see [HARDWARE.md](../HARDWARE.md#headphones).

**The NFC reader.** Tasmota looks for it only once, at boot: if it isn't
powered at that moment, it gives up until the next restart. That's the other
reason for the restart at power-on.

**The battery.** The voltage shown is an estimate (ADC reading x 3.3 / 4095 x
4.252): for an exact value, calibrate it once with a multimeter.
