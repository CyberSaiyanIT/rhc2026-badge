# ---------------------------------------------------------------------------
# status-lvgl.be - graphical status screen for the badge display (LVGL)
#
# For builds WITH LVGL (tasmocompiler-payload-lvgl.json in build/). Without
# LVGL, use status-no-lvgl.be: autoexec.be picks the right one by itself.
#
#   +---------------------------------------------+
#   | ROMHACK CAMP 2026            [SD]    12:01  |  red title bar
#   +---------------------------------------------+
#   | (wifi) 192.168.1.50                -41 dBm  |
#   +--------------+--------------+---------------+
#   | BATTERY      | ESP32        | MEMORY        |
#   | 3.92 V       | 31.5 °C      | 196 kB        |
#   | [=======   ] | chip         | PSRAM 5.7 MB  |
#   | estimate     | temperature  | up 1:02:33    |
#   +--------------+--------------+---------------+
#   | NFC  04:A1:B2:C3:D4:E5:F6                   |
#   +---------------------------------------------+
#
# The Wi-Fi icon is colored by signal, the SD icon is green when a card is
# inserted, and the NFC box lights up with a beep when a tag is read.
#
# Same caveats as the text version: the battery is an ESTIMATE (uncalibrated
# ADC) and the temperature is the chip's, with `SetOption146 1`.
#
# From the Berry console:  status_screen.stop()   status_screen.start()
# ---------------------------------------------------------------------------

import lv
import json
import global

class StatusScreen
  static PERIOD = 5000

  # Colors (24-bit RGB: LVGL converts them).
  static BLACK = 0x000000
  static WHITE = 0xFFFFFF
  static RED = 0xB00000
  static PINK = 0xFFB0B0
  static BOX = 0x1C1C1C
  static BORDER = 0x3A3A3A
  static GREY = 0x9A9A9A
  static GREEN = 0x30D158
  static YELLOW = 0xFFD60A
  static BRIGHT_RED = 0xFF453A
  static CYAN = 0x40C8FF

  var f10, f14, f20, f28
  var scr, box_style
  var clock, sd, wifi_icon, ip, rssi
  var batt, batt_bar, temp, ram, psram, uptime
  var nfc_box, nfc
  var uid, active

  def init()
    lv.start()
    try lv.splash_remove() except .. end
    # The only Montserrat sizes compiled into the firmware: 10, 14, 20, 28.
    self.f10 = lv.montserrat_font(10)
    self.f14 = lv.montserrat_font(14)
    self.f20 = lv.montserrat_font(20)
    self.f28 = lv.montserrat_font(28)
    self.scr = lv.scr_act()
    self.scr.set_style_bg_color(lv.color(self.BLACK), 0)
    self.scr.remove_flag(lv.OBJ_FLAG_SCROLLABLE)

    self.box_style = lv.style()
    self.box_style.set_bg_color(lv.color(self.BOX))
    self.box_style.set_bg_opa(lv.OPA_COVER)
    self.box_style.set_radius(8)
    self.box_style.set_border_width(1)
    self.box_style.set_border_color(lv.color(self.BORDER))
    self.box_style.set_pad_all(0)

    self.build()
    self.uid = nil
    tasmota.add_rule("RC522#UID", /v -> self.tag(v))
    self.active = true
    self.update()
  end

  # --- building blocks ---

  def box(x, y, w, h)
    var o = lv.obj(self.scr)
    o.set_pos(x, y)
    o.set_size(w, h)
    o.add_style(self.box_style, 0)
    o.remove_flag(lv.OBJ_FLAG_SCROLLABLE)
    return o
  end

  def label(parent, x, y, font, color, text)
    var l = lv.label(parent)
    l.set_style_text_font(font, 0)
    l.set_style_text_color(lv.color(color), 0)
    l.set_pos(x, y)
    l.set_text(text)
    return l
  end

  # --- the static part ---

  def build()
    # Title bar
    var t = lv.obj(self.scr)
    t.set_pos(0, 0)
    t.set_size(320, 36)
    t.set_style_bg_color(lv.color(self.RED), 0)
    t.set_style_bg_opa(lv.OPA_COVER, 0)
    t.set_style_radius(0, 0)
    t.set_style_border_width(0, 0)
    t.set_style_pad_all(0, 0)
    t.remove_flag(lv.OBJ_FLAG_SCROLLABLE)
    self.label(t, 10, 7, self.f20, self.WHITE, "ROMHACK CAMP")
    self.label(t, 160, 12, self.f14, self.PINK, "2026")
    self.sd = self.label(t, 222, 9, self.f14, self.GREY, lv.SYMBOL_SD_CARD)
    self.clock = self.label(t, 250, 7, self.f20, self.WHITE, "--:--")

    # Network
    var n = self.box(6, 42, 308, 52)
    self.wifi_icon = self.label(n, 10, 15, self.f20, self.GREY, lv.SYMBOL_WIFI)
    self.ip = self.label(n, 42, 10, self.f28, self.WHITE, "...")
    self.rssi = self.label(n, 242, 30, self.f10, self.GREY, "")

    # Battery
    var b = self.box(6, 100, 100, 82)
    self.label(b, 8, 6, self.f10, self.GREY, "BATTERY")
    self.batt = self.label(b, 8, 20, self.f20, self.WHITE, "-")
    self.batt_bar = lv.bar(b)
    self.batt_bar.set_pos(8, 50)
    self.batt_bar.set_size(84, 10)
    self.batt_bar.set_range(330, 420)            # hundredths of a volt
    self.batt_bar.set_style_bg_color(lv.color(self.BORDER), lv.PART_MAIN)
    self.label(b, 8, 66, self.f10, self.GREY, "estimate")

    # Temperature
    var c = self.box(110, 100, 100, 82)
    self.label(c, 8, 6, self.f10, self.GREY, "ESP32")
    self.temp = self.label(c, 8, 20, self.f20, self.WHITE, "-")
    self.label(c, 8, 50, self.f10, self.GREY, "chip")
    self.label(c, 8, 64, self.f10, self.GREY, "temperature")

    # Memory and uptime
    var m = self.box(214, 100, 100, 82)
    self.label(m, 8, 6, self.f10, self.GREY, "MEMORY")
    self.ram = self.label(m, 8, 20, self.f20, self.WHITE, "-")
    self.psram = self.label(m, 8, 50, self.f10, self.GREY, "")
    self.uptime = self.label(m, 8, 64, self.f10, self.GREY, "")

    # NFC
    self.nfc_box = self.box(6, 188, 308, 46)
    self.label(self.nfc_box, 10, 16, self.f14, self.GREY, "NFC")
    self.nfc = self.label(self.nfc_box, 56, 12, self.f20, self.GREY, "hold a tag near")
  end

  # --- the values ---

  def update()
    if !self.active return end

    var rt = tasmota.rtc()
    if tasmota.time_dump(rt["local"])["year"] > 2020
      self.clock.set_text(tasmota.strftime("%H:%M", rt["local"]))
    end
    var sd = global.contains("badge") && global.badge.sd_present()
    self.sd.set_style_text_color(lv.color(sd ? self.GREEN : self.BORDER), 0)

    var w = tasmota.wifi()
    if w.find("up")
      var q = w["rssi"]
      self.ip.set_text(w["ip"])
      self.rssi.set_text(format("%i dBm", q))
      self.wifi_icon.set_style_text_color(lv.color(q > -60 ? self.GREEN : (q > -75 ? self.YELLOW : self.BRIGHT_RED)), 0)
    else
      self.ip.set_text("not connected")
      self.rssi.set_text("")
      self.wifi_icon.set_style_text_color(lv.color(self.BRIGHT_RED), 0)
    end

    var s = json.load(tasmota.read_sensors())
    if s == nil s = {} end

    var a = s.find("ANALOG")
    if a != nil && a.find("A1") != nil
      var v = a["A1"] / 4095.0 * 3.3 * 4.252
      var col = v >= 3.7 ? self.GREEN : (v >= 3.5 ? self.YELLOW : self.BRIGHT_RED)
      self.batt.set_text(format("%.2f V", v))
      self.batt_bar.set_value(int(v * 100), lv.ANIM_OFF)
      self.batt_bar.set_style_bg_color(lv.color(col), lv.PART_INDICATOR)
    end

    var e = s.find("ESP32")
    if e != nil && e.find("Temperature") != nil
      self.temp.set_text(format("%.1f °C", e["Temperature"]))
    else
      self.temp.set_text("-")
    end

    var m = tasmota.memory()
    self.ram.set_text(format("%i kB", m["heap_free"]))
    self.psram.set_text(format("PSRAM %.1f MB", m.find("psram_free", 0) / 1024.0))
    var t = tasmota.millis() / 1000
    self.uptime.set_text(format("up %i:%02i:%02i", t / 3600, (t / 60) % 60, t % 60))

    tasmota.set_timer(self.PERIOD, /-> self.update())
  end

  # NFC reader event: UID in cyan, box border lit for two seconds, beep.
  def tag(v)
    self.uid = str(v)
    if !self.active return end
    self.nfc.set_text(self.uid)
    self.nfc.set_style_text_color(lv.color(self.CYAN), 0)
    self.nfc_box.set_style_border_color(lv.color(self.CYAN), 0)
    self.nfc_box.set_style_border_width(2, 0)
    tasmota.set_timer(2000, def ()
      self.nfc_box.set_style_border_color(lv.color(self.BORDER), 0)
      self.nfc_box.set_style_border_width(1, 0)
    end)
    tasmota.cmd("I2SRtttl beep:d=16,o=6,b=200:e7,p,a7", true)
  end

  def stop()
    self.active = false
  end

  def start()
    if self.active return end
    self.active = true
    self.update()
  end
end

status_screen = StatusScreen()
