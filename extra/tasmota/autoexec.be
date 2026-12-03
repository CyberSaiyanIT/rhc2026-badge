# ---------------------------------------------------------------------------
# autoexec.be - run by Tasmota at every boot
#
# Upload it to the badge's flash filesystem with exactly this name: it's the
# file the Berry interpreter looks for at startup.
#
# THE BOOT ORDER PROBLEM
#
# The display reset (P1.6) and the NFC reader power (P1.4) live on the
# AW9523B expander, which only these scripts know how to drive. But Tasmota's
# drivers start BEFORE this file. From the badge's boot log:
#
#   00:00:00.651  DSP: ILI9341 initialized
#   00:00:00.776  MFR: RC522 Rfid Reader detected ...
#   00:00:00.826  AW9523: initialized              <- this file
#
# So both drivers find the expander as it was left by the previous run.
#
# - After a SOFTWARE RESTART that's fine: the AW9523B **keeps its registers**
#   ("The expander clears its configuration only on a power cycle", from the
#   original firmware), so the reset is already released and the rail is on.
# - After a POWER CYCLE it isn't: the expander starts from scratch, and the
#   drivers probe a panel and a reader that aren't ready.
#
# Neither uDisplay nor the RC522 driver can be told to initialise again from
# outside (`DisplayText [i]` on a TFT does not resend the init sequence).
#
# THE FIX: after a cold boot, set up the expander and restart ONCE. On the
# second run the expander is ready before the drivers start. After a software
# restart this block does nothing, so there's no restart loop.
#
# Tested: powered on from battery after hours off, the badge restarted once by
# itself (~30 s after power-on) and then the display and NFC reader worked.
# ---------------------------------------------------------------------------

# The expander: power rails and buttons. It never asserts the display reset,
# it only forces it high (released). Must come first.
load("aw9523.be")

# `global.badge`, not `badge`: Berry **compiles the whole file before running
# its first line**, and at that point the global `badge` doesn't exist yet -
# `aw9523.be` creates it when it runs. With `badge.rfid(true)` the whole file
# fails with "syntax_error - 'badge' undeclared" and NOTHING in it runs.
import global
import string

# NFC reader power, with the 50 ms startup from the devicetree.
global.badge.rfid(true)

# Cold boot -> one restart, so the drivers find the expander ready.
var reason = ""
var st = tasmota.cmd("Status 1", true)
if isinstance(st, map) && st.contains("StatusPRM")
  reason = st["StatusPRM"]["RestartReason"]
end
if string.find(string.tolower(reason), "power on") >= 0
  print("BADGE: cold boot (" + reason + "), restarting once for display and NFC")
  tasmota.cmd("Restart 1", true)
end

# The audio DAC. Needs a build with USE_I2S_AUDIO (the configurations in
# build/ have it) and, once, `I2SConfig {"Tx":{"SlotConfig":2,"Gain":80}}`:
# see README.md. If the DAC doesn't answer, the script just says so.
load("es8156.be")

# The status screen (IP, Wi-Fi, battery, temperature, memory, last NFC tag),
# optional. With LVGL in the firmware it loads status-lvgl.be, otherwise the
# text-only status-no-lvgl.be. If the files aren't there, nothing happens.
import path
var has_lvgl = false
try
  import lv
  has_lvgl = true
except ..
end
if has_lvgl && path.exists("status-lvgl.be")
  load("status-lvgl.be")
elif path.exists("status-no-lvgl.be")
  load("status-no-lvgl.be")
end
