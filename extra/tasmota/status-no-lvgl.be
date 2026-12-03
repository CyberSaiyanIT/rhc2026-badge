# ---------------------------------------------------------------------------
# status-no-lvgl.be - text-only status screen for the badge display
#
# For builds WITHOUT LVGL (it only uses `DisplayText`). With LVGL, use
# status-lvgl.be instead: autoexec.be picks the right one by itself.
#
# Black background, a red title bar, then:
#
#   IP        address on the Wi-Fi network
#   WiFi      signal in dBm and quality
#   Battery   cell voltage, estimated from the ADC on GPIO6
#   Temp      ESP32 internal temperature (needs `SetOption146 1`)
#   RAM       free memory, internal and PSRAM
#   Uptime    time since boot
#   NFC       UID of the last tag read, with a beep
#
# and at the bottom the time (large), the date (small) and whether a microSD
# is inserted. It refreshes every 5 seconds and only redraws the lines that
# changed, so the display doesn't flicker.
#
# From the Berry console:
#   status_screen.stop()     stop refreshing (the display keeps what it shows)
#   status_screen.start()    redraw everything and resume
#
# The battery is an ESTIMATE: raw 12-bit reading x 3.3 V / 4095 x 4.252 (the
# devicetree's divider). The ADC full scale isn't calibrated.
# ---------------------------------------------------------------------------

import json
import global

class StatusScreen
  # RGB565 colors, in decimal as DisplayText wants them.
  static BLACK = 0
  static WHITE = 65535
  static YELLOW = 65504
  static RED = 45056         # the dark red of the title bar
  static BRIGHT_RED = 63488
  static GREEN = 2016
  static CYAN = 2047
  static GREY = 33808
  static DARK_GREY = 16904

  static PERIOD = 5000
  static X_VALUE = 112       # values start here; labels at x = 8
  static WIDTH = 17          # characters in a value, 12 pixels each

  # Label and line (y) of each item. Size-2 text is 16 pixels tall: one line
  # every 24 leaves some room.
  static LINES = [
    ["IP", 50], ["WiFi", 74], ["Battery", 98], ["Temp", 122],
    ["RAM", 146], ["Uptime", 170], ["NFC", 194],
  ]

  var drawn        # text already on screen for each item
  var uid
  var active

  def init()
    self.uid = nil
    tasmota.add_rule("RC522#UID", /v -> self.tag(v))
    self.start()
  end

  def dt(s)
    tasmota.cmd("DisplayText " + s, true)
  end

  # The static part: background, title bar, labels.
  def frame()
    tasmota.cmd("DisplayMode 0", true)
    self.dt(format("[x0y0C%iR320:240][x0y0C%iR320:40]", self.BLACK, self.RED))
    self.dt(format("[s2x10y12C%i]ROMHACK CAMP 2026[s1x262y16]Tasmota", self.WHITE))
    for l : self.LINES
      self.dt(format("[s2x8y%iC%i]%s", l[1], self.YELLOW, l[0]))
    end
    self.drawn = {}
  end

  # Redraw an item only if its text changed: first a black rectangle over the
  # old value, then the new one.
  def value(y, text, color)
    text = text[0 .. self.WIDTH - 1]
    if self.drawn.find(y) == text return end
    self.drawn[y] = text
    self.dt(format("[x%iy%iC%iR%i:16][s2x%iy%iC%i]%s",
      self.X_VALUE, y, self.BLACK, 320 - self.X_VALUE, self.X_VALUE, y, color, text))
  end

  # Bottom bar: large time, small date next to it, microSD on the right.
  # Size-2 characters are 12 pixels wide, size-1 six.
  def footer(time, date, sd)
    var key = time + date + sd
    if self.drawn.find("footer") == key return end
    self.drawn["footer"] = key
    var x_sd = 320 - 8 - size(sd) * 12
    self.dt(format("[x0y216C%iR320:24][s2x8y220C%i]%s[s1x%iy228]%s[s2x%iy220]%s",
      self.DARK_GREY, self.WHITE, time, 8 + size(time) * 12 + 6, date, x_sd, sd))
  end

  def update()
    if !self.active return end

    var w = tasmota.wifi()
    if w.find("up")
      self.value(50, w["ip"], self.WHITE)
      self.value(74, format("%i dBm  %i%%", w["rssi"], w["quality"]), self.WHITE)
    else
      self.value(50, "not connected", self.BRIGHT_RED)
      self.value(74, "-", self.GREY)
    end

    var s = json.load(tasmota.read_sensors())
    if s == nil s = {} end

    var a = s.find("ANALOG")
    if a != nil && a.find("A1") != nil
      var v = a["A1"] / 4095.0 * 3.3 * 4.252
      var c = v >= 3.7 ? self.GREEN : (v >= 3.5 ? self.YELLOW : self.BRIGHT_RED)
      self.value(98, format("%.2f V (est.)", v), c)
    else
      self.value(98, "-", self.GREY)
    end

    var e = s.find("ESP32")
    if e != nil && e.find("Temperature") != nil
      self.value(122, format("%.1f C (ESP32)", e["Temperature"]), self.WHITE)
    else
      self.value(122, "SetOption146 1", self.GREY)
    end

    var m = tasmota.memory()
    self.value(146, format("%i kB  ps %.1f MB", m["heap_free"], m.find("psram_free", 0) / 1024.0), self.WHITE)

    var t = tasmota.millis() / 1000
    self.value(170, format("%id %02i:%02i:%02i", t / 86400, (t / 3600) % 24, (t / 60) % 60, t % 60), self.WHITE)

    if self.uid == nil
      self.value(194, "hold a tag near", self.GREY)
    else
      self.value(194, self.uid, self.CYAN)
    end

    var r = tasmota.rtc()
    var time = "--:--"
    var date = ""
    if tasmota.time_dump(r["local"])["year"] > 2020
      time = tasmota.strftime("%H:%M", r["local"])
      date = tasmota.strftime("%d/%m/%Y", r["local"])
    end
    var sd = global.contains("badge") && global.badge.sd_present()
    self.footer(time, date, sd ? "microSD yes" : "microSD no")

    tasmota.set_timer(self.PERIOD, /-> self.update())
  end

  # NFC reader event: show the UID right away and beep.
  def tag(v)
    self.uid = str(v)
    if self.active
      self.value(194, self.uid, self.CYAN)
      tasmota.cmd("I2SRtttl beep:d=16,o=6,b=200:e7,p,a7", true)
    end
  end

  def stop()
    self.active = false
  end

  def start()
    self.active = false
    self.frame()
    self.active = true
    self.update()
  end
end

status_screen = StatusScreen()
