# Badge hardware

Pinout and notes for anyone writing firmware for the badge. Sources: the
devicetree
([`romhack,1.0.dts`](../firmware/tactility/Devices/romhack2026-badge/romhack,1.0.dts)),
the [schematic](../hardware/SCHEMATIC.pdf) and the firmware code. Where the
[board's pin table](../firmware/tactility/Devices/romhack2026-badge/docs/README.md)
disagrees, the devicetree is right (see [the end](#discrepancies)).

Everything below has been checked on a real badge, with ESPHome or Tasmota.

## System

ESP32-S3 with 16 MB of quad SPI flash and 8 MB of **octal** PSRAM (so on
Tasmota you need the `qio_opi` variant). ILI9341 320x240 display over SPI.

## GPIOs

| Pin | Function |
|---|---|
| GPIO0 | BOOT button, also used as NEXT |
| GPIO3 | 22 WS2812 LEDs (GRB order) |
| GPIO4 / 5 / 7 | microSD CLK / CMD / D0 (1-bit SDMMC) |
| GPIO6 | battery, ADC1 channel 5 |
| GPIO8 | interrupt line of the AW9523B expander |
| GPIO9 | display DC |
| GPIO10 | I2S MCLK |
| GPIO11 / 12 / 13 | SPI2 MOSI / SCLK / MISO |
| GPIO15 | SPI2 CS, display |
| GPIO16 / 17 | I2C SCL / SDA |
| GPIO21 | display backlight, PWM |
| GPIO43 | I2S BCLK |
| GPIO44 | SPI2 CS, NFC reader |
| GPIO45 | I2S data out |
| GPIO46 | I2S word select |

The I2C bus has the AW9523B expander (`0x58`) and the ES8156 audio DAC
(`0x08`).

GPIO0, 3, 45 and 46 are strapping pins: the badge uses them anyway, and
ESPHome points it out on every build.

The battery goes through a divider: cell voltage = pin voltage x 4.252.

The other ESP32-S3 GPIOs (1, 2, 18, 38-42, 47, 48) go to the display's 50-pin
connector, for its parallel RGB interface, which isn't used here. There are no
free GPIOs on a header.

## Connectors

| | Type | What |
|---|---|---|
| J1 | JST SH 4-pin, 1 mm | I2C: 1 GND, 2 3V3, 3 SCL, 4 SDA |
| J6 | JST SH 2-pin, 1 mm | speaker |
| P1 | JST PH 2-pin, 2 mm | battery |
| J2 | test pads | debug UART: GND, TX (GPIO43), RX (GPIO44), 3V3, VIN |

J1 looks like a Qwiic/STEMMA QT port, but **SDA and SCL are swapped**
compared to the standard (Qwiic is 3 = SDA, 4 = SCL): a stock Qwiic cable
won't work as is. The bus is the same one used by the expander and the DAC.

The debug UART pins are shared: TX with the I2S bit clock, RX with the NFC
reader's chip select.

## The AW9523B expander

Most of what isn't on a GPIO is here: eight buttons, the display reset, the
microSD card detect and all the power rails. Without a driver for the
expander the LEDs stay off, the display stays in reset and the NFC reader has
no power.

Pins are numbered `0..15`: `0..7` are P0.0..P0.7, `8..15` are P1.0..P1.7.

| Pin | Function |
|---|---|
| 0 | button B (confirm) |
| 1 | button PLAY |
| 2 | button RIGHT |
| 3 | button DOWN |
| 5 | button LEFT |
| 6 | button UP |
| 7 | amplifier shutdown (active low) |
| 8 | button PREV |
| 9 | button A (back) |
| 10 | 5V boost |
| 11 | microSD inserted (low = inserted) |
| 12 | NFC reader power (needs 50 ms to start) |
| 14 | display reset |
| 15 | LED power (needs the boost on) |

Buttons are active low. Pins 4 and 13 aren't connected. The expander's
interrupt output goes to GPIO8, but neither the original firmware nor the
configurations here use it: they poll the buttons.

Three things that cost time when writing a driver:

- in the configuration registers `1` means **input**, the opposite of most
  other expanders;
- P0 starts as open-drain: to drive an output it has to be switched to
  push-pull (bit 4 of register `0x11`);
- the expander **keeps its registers across a software restart** and only
  loses them on a power cycle. So a firmware can work after a `restart` and
  fail after the battery has been disconnected.

Power order matters: first the 5V boost, then the LED rail and the amplifier,
which depend on it.

## NFC reader

The BOM says Ci522, but the chip behaves exactly like an NXP MFRC522 v2.0
(`VersionReg = 0x92`). Any MFRC522 driver works, on SPI2 with CS on GPIO44,
powered by expander pin 12. It shares the bus with the display without
problems.

## Audio

The ES8156 DAC sends its right output to the speaker amplifier, and both
outputs straight to the headphone jack, with no headphone amplifier. So:

- the speaker is mono and plays **only the right channel**;
- the headphones get line level, and the 22 uF coupling capacitors cut some
  bass.

The badge has no microphone.

### Headphones

With **headsets that have a microphone** (4-pole plug) nothing comes out of
the headphones, whatever the firmware.

Measuring the jack with a multimeter, headset plugged in, the headset's
common return doesn't touch the badge's ground: it only reaches it through
the microphone (~1.2 kohm). So the headset plays the difference between left
and right, and since the badge plays mono that difference is zero. Indeed,
muting just one channel in the DAC makes the same headset play loud.

Headphones without a microphone should work, but haven't been tested. A
possible software workaround is muting the left channel, which keeps the
speaker working.

## Discrepancies

The devicetree and the board's pin table disagree in three places:

- **I2S word select**: the table says GPIO44, but that's the NFC reader's CS.
  It's GPIO46;
- **display clock**: the devicetree asks for 60 MHz, which the ESP32-S3 can't
  generate. 80 MHz (ESPHome) and 40 MHz (Tasmota) both work;
- **I2S MCLK**: GPIO10 is missing from the table, but it's needed.
