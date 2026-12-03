# ---------------------------------------------------------------------------
# AW9523B I/O expander driver for the RomHack Camp 2026 badge, in Berry
#
# Tasmota has no AW9523B driver, and on the badge this expander carries:
#
#   - eight of the eleven buttons
#   - the display reset
#   - the microSD card detect
#   - ALL FOUR switched power rails
#
# The last one is what matters: without the 5V boost (P1.2) the LEDs stay
# dark, because their power MOSFET (P1.7) sits after the boost. So on Tasmota
# a template alone can't even light the LEDs.
#
# Registers and pin map come from the badge's own driver
# (`Drivers/aw9523b-module/source/aw9523b.cpp`) and its devicetree. Tested on
# the badge: power rails, LEDs, all eight buttons, card detect, display reset,
# NFC rail and audio amplifier.
#
# USAGE
#   1. upload this file to the Tasmota filesystem (Console > Manage File system)
#   2. put  load("aw9523.be")  in `autoexec.be`
#   3. restart
#
# Then, from the Berry console:
#   badge.leds_on()        5V boost + LED rail, in the right order
#   badge.display_reset()  reset pulse to the panel
#   badge.amp(true)        audio amplifier on
#   badge.rfid(true)       NFC reader power on
#   badge.keys()           16-bit mask of the buttons currently pressed
#   badge.sd_present()     true if a microSD card is inserted
# ---------------------------------------------------------------------------

var AW_ADDR = 0x58

# Registers, from the badge firmware's aw9523b.cpp.
# WATCH OUT: in the configuration registers **1 = input, 0 = output**, the
# opposite of most other expanders. Code adapted from a PCF8574 driver ends up
# with every pin inverted, without any error.
var REG_INPUT_P0  = 0x00
var REG_INPUT_P1  = 0x01
var REG_OUTPUT_P0 = 0x02
var REG_OUTPUT_P1 = 0x03
var REG_CONFIG_P0 = 0x04
var REG_CONFIG_P1 = 0x05
var REG_ID        = 0x10   # should read 0x23
var REG_GCR       = 0x11   # bit 4: 0 = P0 open-drain (default), 1 = push-pull

var GCR_P0_PUSH_PULL = 0x10

# Pin map, from the badge devicetree. Linear numbering:
# 0..7 = P0.0..P0.7, 8..15 = P1.0..P1.7.
#
#   P0.0  0  button B (enter/confirm)      active low
#   P0.1  1  button PLAY                   active low
#   P0.2  2  button RIGHT                  active low
#   P0.3  3  button DOWN                   active low
#   P0.4  4  not connected
#   P0.5  5  button LEFT                   active low
#   P0.6  6  button UP                     active low
#   P0.7  7  amplifier shutdown            OUTPUT, active low
#   P1.0  8  button PREV                   active low
#   P1.1  9  button A (back)               active low
#   P1.2 10  5V boost enable               OUTPUT
#   P1.3 11  microSD present               input, low = inserted
#   P1.4 12  NFC reader power              OUTPUT, 50 ms startup
#   P1.5 13  unused
#   P1.6 14  display reset                 OUTPUT
#   P1.7 15  LED rail enable               OUTPUT, needs the boost

# Configuration: 1 = input, 0 = output.
# P0: bits 0-6 inputs (buttons + unconnected), bit 7 output (amplifier).
var CFG_P0 = 0x7F
# P1: bits 0,1,3,5 inputs; bits 2,4,6,7 outputs.
var CFG_P1 = 0x2B

class Badge
  var w          # I2C object
  var out0       # local copy of OUTPUT_P0
  var out1       # local copy of OUTPUT_P1

  def init()
    self.w = tasmota.wire_scan(AW_ADDR)
    if self.w == nil
      print("AW9523: not found at 0x58. Check that I2C is on GPIO16/17 in the template.")
      return
    end

    var id = self.w.read(AW_ADDR, REG_ID, 1)
    if id != 0x23
      print(format("AW9523: unexpected ID 0x%02X (expected 0x23) - carrying on anyway", id))
    end

    # P0 comes out of reset as open-drain, so it can't drive an active-high
    # output. The original driver always switches it to push-pull; so do we.
    #
    # The LEDMODE registers (0x12/0x13) must NOT be touched: their reset value
    # is already GPIO mode, and the badge driver never writes them.
    var gcr = self.w.read(AW_ADDR, REG_GCR, 1)
    self.w.write(AW_ADDR, REG_GCR, gcr | GCR_P0_PUSH_PULL, 1)

    # Set the output values BEFORE making the pins outputs, so there's no
    # glitch when they switch direction.
    #
    # Start from what the latch already holds, not from zero. An earlier
    # version wrote OUTPUT_P1 = 0x00, which pulled the panel reset (P1.6) low
    # ~150 ms after uDisplay had initialised it: the panel went back into
    # reset and never came out, while the log still said "ILI9341
    # initialized" and every drawing command was accepted. (`DisplayText [i]`
    # doesn't help: on a TFT it does not resend the init sequence.)
    #
    # Rule: **this file never asserts the panel reset**. P1.6 is only ever
    # forced HIGH (released).
    var cur0 = self.w.read(AW_ADDR, REG_OUTPUT_P0, 1)
    var cur1 = self.w.read(AW_ADDR, REG_OUTPUT_P1, 1)
    # P0: amplifier off. It's active low, so "off" means bit set.
    self.out0 = cur0 | 0x80
    # P1: whatever is there already, plus the panel reset released.
    self.out1 = cur1 | 0x40
    self.w.write(AW_ADDR, REG_OUTPUT_P0, self.out0, 1)
    self.w.write(AW_ADDR, REG_OUTPUT_P1, self.out1, 1)

    self.w.write(AW_ADDR, REG_CONFIG_P0, CFG_P0, 1)
    self.w.write(AW_ADDR, REG_CONFIG_P1, CFG_P1, 1)

    print("AW9523: initialized")
  end

  # Write a single bit of P1, keeping the local copy in sync.
  def set1(bit, on)
    if self.w == nil return end
    if on
      self.out1 = self.out1 | (1 << bit)
    else
      self.out1 = self.out1 & (0xFF - (1 << bit))
    end
    self.w.write(AW_ADDR, REG_OUTPUT_P1, self.out1, 1)
  end

  def set0(bit, on)
    if self.w == nil return end
    if on
      self.out0 = self.out0 | (1 << bit)
    else
      self.out0 = self.out0 & (0xFF - (1 << bit))
    end
    self.w.write(AW_ADDR, REG_OUTPUT_P0, self.out0, 1)
  end

  # 5V boost: P1.2. The devicetree gives it 2 ms to start.
  def boost(on)
    self.set1(2, on)
    if on tasmota.delay(5) end
  end

  # LED rail: P1.7, a MOSFET after the boost. Turning it on without the boost
  # does nothing, so `leds_on()` does both steps in order.
  def leds_on()
    self.boost(true)
    self.set1(7, true)
  end

  def leds_off()
    self.set1(7, false)
  end

  # Audio amplifier: P0.7, SHUTDOWN active low (pin low = on). The FM8002A
  # runs off the 5V boost.
  def amp(on)
    if on self.boost(true) end
    self.set0(7, !on)
  end

  # NFC reader: P1.4. The devicetree asks for 50 ms startup and at least
  # 10 ms off between two power-ups.
  def rfid(on)
    self.set1(4, on)
    if on tasmota.delay(50) end
  end

  # Display reset: P1.6. Low pulse, then release. After this the panel needs
  # to be initialised again, i.e. a Tasmota restart.
  def display_reset()
    self.set1(6, false)
    tasmota.delay(10)
    self.set1(6, true)
    tasmota.delay(120)
  end

  # 16-bit mask of the pressed buttons. Buttons are active low, so read and
  # invert; only pressed buttons stay at 1, with the linear numbering above.
  def keys()
    if self.w == nil return 0 end
    var p0 = self.w.read(AW_ADDR, REG_INPUT_P0, 1)
    var p1 = self.w.read(AW_ADDR, REG_INPUT_P1, 1)
    var raw = ((0xFF - p1) << 8) | (0xFF - p0)
    # mask out the bits that aren't buttons: P0.4, P0.7, P1.2..P1.7
    return raw & 0x036F
  end

  # microSD inserted: P1.3, low = present.
  def sd_present()
    if self.w == nil return false end
    var p1 = self.w.read(AW_ADDR, REG_INPUT_P1, 1)
    return (p1 & 0x08) == 0
  end
end

badge = Badge()

# At boot: power rails up, in the order the devicetree prescribes.
#
# display_reset() is NOT called here: uDisplay has already initialised the
# panel before this file runs, and resetting it now would turn it off with
# nobody to turn it back on.
badge.leds_on()

# ---------------------------------------------------------------------------
# Buttons as Tasmota events
#
# Every press publishes `Badge#Key=<n>`, usable in rules:
#   Rule1 ON Badge#Key=0 DO Power1 TOGGLE ENDON
# where <n> is the linear pin number (0 = button B, 9 = button A, ...).
#
# The BOOT button (GPIO0, also NEXT) doesn't go through here: it's a direct
# GPIO, handled by Tasmota as Button1 from the template.
#
# A driver with `every_100ms` rather than a cron job: Tasmota's cron has
# one-second resolution, which would miss half the presses.
# ---------------------------------------------------------------------------

class BadgeKeys : Driver
  var last

  def init()
    self.last = 0
  end

  def every_100ms()
    var k = badge.keys()
    if k == self.last return end
    var i = 0
    while i < 16
      var m = 1 << i
      if (k & m) && !(self.last & m)
        tasmota.publish_result(format('{"Badge":{"Key":%d}}', i), "RESULT")
      end
      i += 1
    end
    self.last = k
  end
end

badge_keys = BadgeKeys()
tasmota.add_driver(badge_keys)
