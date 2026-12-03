# ---------------------------------------------------------------------------
# ES8156 audio DAC driver for the RomHack Camp 2026 badge, in Berry
#
# Tasmota can do I2S, but the badge's DAC has to be **configured over I2C**
# before it makes any sound, and Tasmota has no ES8156 driver it actually
# uses. Without this file the I2S data goes out and the speaker stays silent.
#
# Tested on the badge: I2SRtttl melodies and I2SSay speech come out of the
# speaker. The register sequence is the one from ESPHome's `es8156` driver,
# cross-checked against Espressif's esp_codec_dev: same values, same order.
#
# It also needs:
#   1. a Tasmota build with `USE_I2S_AUDIO` (the official one doesn't have it,
#      `I2SGain` answers `Unknown`; the builds from build/ do);
#   2. the amplifier on: `badge.amp(true)` from `aw9523.be`. This file does it
#      by itself around every sound (see `audio()` below).
#
# USAGE
#   1. upload this file to the Tasmota filesystem
#   2. in `autoexec.be`, AFTER the aw9523.be line:  load("es8156.be")
#   3. once, from the console (the I2S config is only read at boot):
#        I2SConfig {"Tx":{"SlotConfig":2,"Gain":80}}
#        Restart 1
#      SlotConfig 2 is the "Philips" I2S format this file sets the DAC to.
#      The gain defaults to 10, almost silent; set it in I2SConfig, because
#      `I2SGain 80` goes back to 10 after a restart.
#
# To hear something without any file:
#   I2SRtttl beep:d=4,o=5,b=120:a,p,a6
#   I2SSay hello
#
# From the Berry console:
#   codec.volume(80)     volume in percent (100 = 0 dB)
#   codec.mute(true)     mute / unmute
#   codec.dump()         read back the key registers, to see if it's alive
# ---------------------------------------------------------------------------

import global

var ES_ADDR = 0x08

class ES8156
  var w

  # Init sequence, register by register (from ESPHome's es8156 driver).
  static INIT = [
    # REG02 MODE CONFIG 1: bit 2 SOFT_MODE_SEL = 1, volume and mute are
    # controlled over I2C instead of by pins.
    [0x02, 0x04],
    # REG20/21/23: analog chain, ~120% bias, VMID at VDDA/2.
    [0x20, 0x2A],
    [0x21, 0x3C],
    # REG22: LINE OUT mode (HPSW = 0), output not muted. Right for the badge:
    # the headphone jack takes the line outputs directly and HPCOM isn't
    # wired. See ../HARDWARE.md.
    [0x22, 0x00],
    # REG24: VREFBUF, HPCOM and DACVRP in low power, DAC at full power.
    [0x24, 0x07],
    [0x23, 0x00],
    # REG0A/0B: fast state machine transitions.
    [0x0A, 0x01],
    [0x0B, 0x01],
    # REG11: format. Bits 2:0 = 0 -> I2S, bits 6:4 = 0 -> 24-bit word.
    # The stream is 16-bit, which would be 0x30; ESPHome uses 0x00. Both
    # work under Tasmota, so 0x00 stays.
    [0x11, 0x00],
    # REG19: equalizer off.
    [0x19, 0x20],
    # REG0D: parallel-to-serial converter.
    [0x0D, 0x14],
    [0x09, 0x00],
    # REG18: stereo routing L->L, R->R, no inversion.
    # On the badge the speaker only gets ROUTP, i.e. the RIGHT channel.
    # For mono on both channels use 0x20 here (bits 5:4 = 2, R on both).
    [0x18, 0x00],
    # REG08: all internal clocks enabled.
    [0x08, 0x3F],
    # REG00: digital reset, then state machine on.
    [0x00, 0x02],
    [0x00, 0x03],
    # REG25: analog blocks powered up.
    [0x25, 0x20],
  ]

  def init()
    self.w = tasmota.wire_scan(ES_ADDR)
    if self.w == nil
      print("ES8156: not found at 0x08. Check I2C on GPIO16/17 and the 5V boost.")
      return
    end
    for p : self.INIT
      self.w.write(ES_ADDR, p[0], p[1], 1)
    end
    self.volume(90)
    print("ES8156: initialized")
  end

  # REG14: digital volume, 0.5 dB per step: 0x00 = -95.5 dB (mute),
  # 0xBF = 0 dB, 0xFF = +32 dB. ESPHome maps 0..100% onto the whole 0..255,
  # so above 75% it adds gain and a full-scale signal clips. Here 100% = 0 dB
  # and each point is 0.5 dB: 70% = -15 dB, 0 = mute.
  def volume(pct)
    if self.w == nil return end
    if pct < 0 pct = 0 end
    if pct > 100 pct = 100 end
    self.w.write(ES_ADDR, 0x14, pct == 0 ? 0 : 0x5B + pct, 1)
  end

  # REG13: bits 1 and 2 mute the two channels.
  def mute(on)
    if self.w == nil return end
    var r = self.w.read(ES_ADDR, 0x13, 1)
    if on
      r = r | 0x06
    else
      r = r & 0xF9
    end
    self.w.write(ES_ADDR, 0x13, r, 1)
  end

  # Hook from Tasmota's I2S driver: before and after every sound (I2SPlay,
  # I2SRtttl, I2SSay...) it sends Berry the "audio" event with cmd "power"
  # and idx 1 or 0 (xdrv_42_0_i2s_audio_idf51.ino, I2SAudioPower). The
  # amplifier is only on while something plays: idle, it draws current and
  # hisses.
  def audio(cmd, idx, payload, raw)
    if cmd == "power" && global.contains("badge")
      global.badge.amp(idx == 1)
    end
  end

  # Read back a few registers: tells "the DAC doesn't answer" apart from
  # "it answers but no sound comes out".
  def dump()
    if self.w == nil
      print("ES8156: no device")
      return
    end
    for r : [0x00, 0x08, 0x13, 0x14, 0x22, 0x25]
      print(format("  REG%02X = 0x%02X", r, self.w.read(ES_ADDR, r, 1)))
    end
  end
end

codec = ES8156()

# Registered as a driver so it gets the "audio" event and switches the
# amplifier on and off around every sound. To force it on: `badge.amp(true)`.
tasmota.add_driver(codec)
