#ifndef _USER_CONFIG_OVERRIDE_H_
#define _USER_CONFIG_OVERRIDE_H_

#ifdef CODE_IMAGE_STR
  #undef CODE_IMAGE_STR
#endif
#define CODE_IMAGE_STR "TasmoCompiler-esp32s3"

#ifdef USE_I2S_AUDIO
  #undef USE_I2S_AUDIO
#endif
#define USE_I2S_AUDIO

#ifdef USE_RC522
  #undef USE_RC522
#endif
#define USE_RC522

#ifdef USE_RC522_DATA_FUNCTION
  #undef USE_RC522_DATA_FUNCTION
#endif
#define USE_RC522_DATA_FUNCTION

#ifdef USE_RC522_TYPE_INFORMATION
  #undef USE_RC522_TYPE_INFORMATION
#endif
#define USE_RC522_TYPE_INFORMATION

#ifdef USE_UNIVERSAL_DISPLAY
  #undef USE_UNIVERSAL_DISPLAY
#endif
#define USE_UNIVERSAL_DISPLAY

#ifdef USE_DISPLAY
  #undef USE_DISPLAY
#endif
#define USE_DISPLAY

#ifdef USE_BERRY
  #undef USE_BERRY
#endif
#define USE_BERRY

#ifdef USE_UFILESYS
  #undef USE_UFILESYS
#endif
#define USE_UFILESYS

#ifdef USE_SDCARD
  #undef USE_SDCARD
#endif
#define USE_SDCARD

#ifdef USE_WS2812
  #undef USE_WS2812
#endif
#define USE_WS2812

#ifdef USE_I2C
  #undef USE_I2C
#endif
#define USE_I2C

#ifdef USE_SPI
  #undef USE_SPI
#endif
#define USE_SPI

#ifdef USE_WEBCAM
  #undef USE_WEBCAM
#endif

#ifdef USE_LVGL
  #undef USE_LVGL
#endif

#ifdef USE_MATTER_DEVICE
  #undef USE_MATTER_DEVICE
#endif

#ifdef USE_ZIGBEE
  #undef USE_ZIGBEE
#endif

#ifdef USE_BLE_ESP32
  #undef USE_BLE_ESP32
#endif

#ifdef USE_MI_ESP32
  #undef USE_MI_ESP32
#endif

// --- RomHack Camp 2026 badge ---
// The NFC reader and the audio DAC sit on buses already declared in the
// template; only the drivers are needed here.

#endif
