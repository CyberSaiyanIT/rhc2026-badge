#include <Tactility/RecursiveMutex.h>
#include <Tactility/Timer.h>
#include <Tactility/LogMessages.h>

#include <app/event.h>
#include <app/manager.h>
#include <app/manifest.h>
#include <app/scheduler.h>

#include <lvgl_window_manager/window_manager.h>

#include <tactility/check.h>
#include <tactility/device.h>
#include <tactility/log.h>
#include <drivers/mfrc522.h>

#include <cstring>
#include <string>
#include <vector>

#include <lvgl/lvgl.h>
#include <lvgl/widgets/toolbar.h>

namespace tt::app::rfid {

extern const ::AppManifest manifest;

namespace {

constexpr auto* TAG = "RfidApp";

struct Context {
    uint32_t appInstanceId;

    RecursiveMutex mutex;
    std::unique_ptr<Timer> scanTimer = nullptr;

    struct Device* rfidDevice = nullptr;
    bool scanning = false;
    bool haveCard = false;
    Mfrc522CardInfo card {};
    std::string shownUid = "";   // UID currently laid out, so the view is only rebuilt for a new card

    lv_obj_t* statusLabelWidget = nullptr;
    lv_obj_t* contentWidget = nullptr;   // scrollable column holding the result labels
};

const char* cardTypeName(Mfrc522CardType type) {
    switch (type) {
        case MFRC522_CARD_MIFARE_CLASSIC_1K: return "MIFARE Classic 1K";
        case MFRC522_CARD_MIFARE_CLASSIC_4K: return "MIFARE Classic 4K";
        case MFRC522_CARD_MIFARE_MINI:       return "MIFARE Mini";
        case MFRC522_CARD_MIFARE_UL_NTAG:    return "NTAG / Ultralight";
        case MFRC522_CARD_ISO14443_4:        return "ISO 14443-4 (locked)";
        default:                             return "Unknown";
    }
}

// The 36 NFC Forum URI prefixes, indexed by the first byte of a URI record's payload.
const char* uriPrefix(uint8_t code) {
    static const char* prefixes[] = {
        "", "http://www.", "https://www.", "http://", "https://", "tel:", "mailto:",
        "ftp://anonymous:anonymous@", "ftp://ftp.", "ftps://", "sftp://", "smb://", "nfs://",
        "ftp://", "dav://", "news:", "telnet://", "imap:", "rtsp://", "urn:", "pop:", "sip:",
        "sips:", "tftp:", "btspp://", "btl2cap://", "btgoep://", "tcpobex://", "irdaobex://",
        "file://", "urn:epc:id:", "urn:epc:tag:", "urn:epc:pat:", "urn:epc:raw:", "urn:epc:", "urn:nfc:",
    };
    return (code < (sizeof(prefixes) / sizeof(prefixes[0]))) ? prefixes[code] : "";
}

// Walks the NDEF message in an NFC Forum Type 2 dump (TLV from page 4) and turns every record into
// one readable line: "URL: ...", "Text: ...", or "NDEF: <tnf/type>" for anything else.
std::vector<std::string> parseNdef(const Mfrc522CardInfo& c) {
    std::vector<std::string> out;
    if (c.dump_block_size != 4 || c.dump_len <= 16) return out;
    const uint8_t* d = c.dump + 16;            // data area starts at page 4
    size_t n = c.dump_len - 16;
    if (c.dump[12] != 0xE1) return out;        // CC magic: not NDEF-formatted

    // Find the NDEF-message TLV (tag 0x03), skipping lock/other TLVs.
    size_t i = 0;
    while (i < n) {
        uint8_t t = d[i++];
        if (t == 0x00) continue;               // NULL TLV
        if (t == 0xFE) return out;              // Terminator
        if (i >= n) break;
        size_t len = d[i++];
        if (len == 0xFF) {                      // 3-byte length
            if (i + 1 >= n) break;
            len = (static_cast<size_t>(d[i]) << 8) | d[i + 1];
            i += 2;
        }
        if (t != 0x03) { i += len; continue; }  // not the NDEF message: skip
        n = (i + len <= n) ? i + len : n;       // bound the walk to the message
        break;
    }

    // Parse the record chain.
    while (i < n) {
        uint8_t hdr = d[i++];
        if (i >= n) break;
        uint8_t tnf = hdr & 0x07;
        bool sr = hdr & 0x10;                   // short record: 1-byte payload length
        bool il = hdr & 0x08;                   // id length present
        uint8_t type_len = d[i++];
        size_t payload_len;
        if (sr) {
            if (i >= n) break;
            payload_len = d[i++];
        } else {
            if (i + 3 >= n) break;
            payload_len = (static_cast<size_t>(d[i]) << 24) | (d[i + 1] << 16) | (d[i + 2] << 8) | d[i + 3];
            i += 4;
        }
        uint8_t id_len = 0;
        if (il) { if (i >= n) break; id_len = d[i++]; }
        if (i + type_len > n) break;
        uint8_t rec_type = (type_len > 0) ? d[i] : 0;
        i += type_len + id_len;
        if (i + payload_len > n) payload_len = n - i; // tolerate a truncated last record
        const uint8_t* payload = d + i;

        if (tnf == 0x01 && rec_type == 'U' && payload_len >= 1) {
            std::string s = "URL: ";
            s += uriPrefix(payload[0]);
            s.append(reinterpret_cast<const char*>(payload + 1), payload_len - 1);
            out.push_back(s);
        } else if (tnf == 0x01 && rec_type == 'T' && payload_len >= 1) {
            uint8_t status = payload[0];
            size_t lang = status & 0x3F;        // language-code length
            if (1 + lang <= payload_len) {
                std::string s = "Text: ";
                s.append(reinterpret_cast<const char*>(payload + 1 + lang), payload_len - 1 - lang);
                out.push_back(s);
            }
        } else {
            char buf[32];
            snprintf(buf, sizeof(buf), "NDEF record (TNF %u, %u B)", tnf, (unsigned) payload_len);
            out.push_back(buf);
        }

        i += payload_len;
        if (hdr & 0x40) break;                  // ME: last record
    }
    return out;
}

// Adds a plain label to the scrollable content column.
void addLine(lv_obj_t* parent, const char* text, const lv_font_t* font) {
    lv_obj_t* label = lv_label_create(parent);
    lv_label_set_text(label, text);
    lv_label_set_long_mode(label, LV_LABEL_LONG_WRAP);
    lv_obj_set_width(label, LV_PCT(100));
    if (font) lv_obj_set_style_text_font(label, font, 0);
}

// Rebuilds the result column for the card now in ctx->card. Called only when the UID changes, so
// the view stays still (and keeps its scroll position) while the same card is held in the field.
void rebuildContent(Context* ctx) {
    lv_obj_t* col = ctx->contentWidget;
    lv_obj_clean(col);

    addLine(col, cardTypeName(ctx->card.type), &lv_font_montserrat_18);

    char uidbuf[64];
    int pos = snprintf(uidbuf, sizeof(uidbuf), "UID: ");
    for (size_t i = 0; i < ctx->card.uid_len && pos < (int) sizeof(uidbuf) - 3; i++) {
        pos += snprintf(uidbuf + pos, sizeof(uidbuf) - pos, "%02X ", ctx->card.uid[i]);
    }
    addLine(col, uidbuf, nullptr);

    std::vector<std::string> records = parseNdef(ctx->card);
    for (const auto& r : records) {
        addLine(col, r.c_str(), nullptr);
    }
    if (records.empty() && ctx->card.ndef_present) {
        std::string t = std::string("Text: ") + ctx->card.ndef_text;
        addLine(col, t.c_str(), nullptr);
    }

    if (ctx->card.dump_len > 0) {
        addLine(col, (ctx->card.dump_block_size == 4) ? "Pages:" : "Blocks:", nullptr);
        int per = ctx->card.dump_block_size;
        int blocks = ctx->card.dump_len / per;
        const char hex[] = "0123456789ABCDEF";
        for (int blk = 0; blk < blocks; blk++) {
            char line[48];
            int p = snprintf(line, sizeof(line), "%c%02d:", (per == 4) ? 'P' : 'B',
                             (ctx->card.dump_first_block + blk) & 0xFF);
            for (int k = 0; k < per && p < (int) sizeof(line) - 4; k++) {
                uint8_t v = ctx->card.dump[blk * per + k];
                line[p++] = ' '; line[p++] = hex[v >> 4]; line[p++] = hex[v & 0x0F];
            }
            line[p] = '\0';
            addLine(col, line, &lv_font_unscii_8);
        }
    }

    lv_obj_scroll_to_y(col, 0, LV_ANIM_OFF);
}

void updateViews(Context* ctx) {
    if (ctx->mutex.lock(100 / portTICK_PERIOD_MS)) {
        lv_label_set_text(ctx->statusLabelWidget,
                          ctx->scanning ? "Scanning - hold a card near the reader" : "Reader off");
        if (ctx->haveCard) {
            char uid[32] = {0};
            int pos = 0;
            for (size_t i = 0; i < ctx->card.uid_len && pos < (int) sizeof(uid) - 2; i++) {
                pos += snprintf(uid + pos, sizeof(uid) - pos, "%02X", ctx->card.uid[i]);
            }
            if (ctx->shownUid != uid) {
                ctx->shownUid = uid;
                rebuildContent(ctx);
            }
        }
        ctx->mutex.unlock();
    }
}

void updateViewsSafely(Context* ctx) {
    lvgl_lock();
    updateViews(ctx);
    lvgl_unlock();
}

void onScanTimer(Context* ctx) {
    struct Device* safe_port = nullptr;
    if (ctx->mutex.lock(100 / portTICK_PERIOD_MS)) {
        safe_port = ctx->rfidDevice;
        ctx->mutex.unlock();
    }
    if (!safe_port) return;

    Mfrc522CardInfo info {};
    if (mfrc522_read_card(safe_port, &info) && info.uid_len > 0) {
        char buf[48] = {0};
        int pos = 0;
        for (size_t i = 0; i < info.uid_len && pos < (int) sizeof(buf) - 3; i++) {
            pos += snprintf(buf + pos, sizeof(buf) - pos, "%02X ", info.uid[i]);
        }
        LOG_I(TAG, "Card: type=%s uid=%s sak=0x%02X ndef=%d dump=%u",
              cardTypeName(info.type), buf, info.sak, (int) info.ndef_present, info.dump_len);
        if (info.ndef_present) {
            LOG_I(TAG, "NDEF text: %s", info.ndef_text);
        }

        if (ctx->mutex.lock(100 / portTICK_PERIOD_MS)) {
            ctx->card = info;
            ctx->haveCard = true;
            ctx->mutex.unlock();
            updateViewsSafely(ctx);
        }
    }
}

void stopScanningIfRunning(Context* ctx);

void startScanning(Context* ctx) {
    if (ctx->mutex.lock(100 / portTICK_PERIOD_MS)) {
        if (!ctx->rfidDevice) {
            if (device_get_first_by_compatible("nxp,mfrc522", &ctx->rfidDevice) != ERROR_NONE) {
                LOG_E(TAG, "MFRC522 device not found!");
                ctx->mutex.unlock();
                return;
            }
        }
        if (!device_is_ready(ctx->rfidDevice)) {
            if (device_start(ctx->rfidDevice) != ERROR_NONE) {
                LOG_E(TAG, "Failed to power on the reader");
                device_put(ctx->rfidDevice);
                ctx->rfidDevice = nullptr;
                ctx->mutex.unlock();
                updateViewsSafely(ctx);
                return;
            }
        }
        LOG_I(TAG, "Starting scan");
        ctx->haveCard = false;
        ctx->shownUid = "";
        ctx->scanning = true;
        ctx->scanTimer = std::make_unique<Timer>(Timer::Type::Periodic, 250, [ctx] { onScanTimer(ctx); });
        ctx->scanTimer->start();
        ctx->mutex.unlock();
        updateViewsSafely(ctx);
    }
}

void stopScanning(Context* ctx) {
    if (ctx->mutex.lock(100 / portTICK_PERIOD_MS)) {
        if (ctx->scanTimer) {
            ctx->scanTimer->stop();
            ctx->scanTimer.reset();
        }
        ctx->scanning = false;
        ctx->mutex.unlock();
    }
}

void stopScanningIfRunning(Context* ctx) {
    stopScanning(ctx);
    if (ctx->mutex.lock(250 / portTICK_PERIOD_MS)) {
        if (ctx->rfidDevice) {
            if (device_is_ready(ctx->rfidDevice)) {
                device_stop(ctx->rfidDevice);
            }
            device_put(ctx->rfidDevice);
            ctx->rfidDevice = nullptr;
        }
        ctx->mutex.unlock();
    }
}

// Up/Down (whichever code the badge keypad sends) scroll the result column.
void onContentKey(lv_event_t* event) {
    auto* col = static_cast<lv_obj_t*>(lv_event_get_user_data(event));
    uint32_t key = lv_event_get_key(event);
    if (key == LV_KEY_UP || key == LV_KEY_PREV) {
        lv_obj_scroll_by(col, 0, 40, LV_ANIM_ON);
    } else if (key == LV_KEY_DOWN || key == LV_KEY_NEXT) {
        lv_obj_scroll_by(col, 0, -40, LV_ANIM_ON);
    }
}

void onBackPressed(lv_event_t* event) {
    auto* ctx = static_cast<Context*>(lv_event_get_user_data(event));
    app_event_emit_close(ctx->appInstanceId);
}

void createWidgets(lv_obj_t* parent, void* userData) {
    auto* ctx = static_cast<Context*>(userData);

    lv_obj_set_flex_flow(parent, LV_FLEX_FLOW_COLUMN);
    lv_obj_set_style_pad_row(parent, 0, LV_STATE_DEFAULT);

    auto* toolbar = lvgl_toolbar_create(parent, "RFID Reader");
    lvgl_toolbar_set_nav_action(toolbar, LV_SYMBOL_CLOSE, onBackPressed, ctx);

    ctx->statusLabelWidget = lv_label_create(parent);
    lv_label_set_text(ctx->statusLabelWidget, "Idle");
    lv_obj_set_style_margin_ver(ctx->statusLabelWidget, 4, 0);

    // The result column: scrollable, focusable, and the only thing the keypad drives, so Up/Down
    // scroll it. The toolbar keeps the back action (the badge's A button).
    auto* col = lv_obj_create(parent);
    lv_obj_set_flex_flow(col, LV_FLEX_FLOW_COLUMN);
    lv_obj_set_width(col, LV_PCT(100));
    lv_obj_set_flex_grow(col, 1);
    lv_obj_set_style_pad_all(col, 6, 0);
    lv_obj_set_style_pad_row(col, 2, 0);
    lv_obj_add_flag(col, LV_OBJ_FLAG_SCROLLABLE);
    // The badge keypad only sends Up/Down to a widget that claims them with USER_2; otherwise those
    // keys just walk the focus ring (see Devices/romhack2026-badge/Source/romhack_keypad.cpp).
    lv_obj_add_flag(col, LV_OBJ_FLAG_USER_2);
    lv_obj_add_event_cb(col, onContentKey, LV_EVENT_KEY, col);
    if (lv_group_t* group = lv_group_get_default()) {
        lv_group_add_obj(group, col);
        lv_group_focus_obj(col);
    }
    ctx->contentWidget = col;
}

int32_t appMain(int argc, char* argv[]) {
    uint32_t appInstanceId = app_scheduler_current_app_id();
    Context ctx;
    ctx.appInstanceId = appInstanceId;

    TaskEventGroup event_group {};
    task_event_group_construct(&event_group);

    AppEventSubscription sub {};
    check(app_event_subscribe(&sub, &event_group) == ERROR_NONE);

    WindowId window = window_manager_create(appInstanceId, createWidgets, &ctx);

    // The reader is the whole point of the app, so start scanning straight away.
    startScanning(&ctx);

    bool shouldClose = false;
    while (!shouldClose) {
        task_event_group_wait_any(&event_group, nullptr, portMAX_DELAY);

        AppEvent event {};
        while (app_event_poll(&sub, &event) == ERROR_NONE) {
            if (event.type == APP_EVENT_CLOSE) {
                stopScanningIfRunning(&ctx);
                shouldClose = true;
                break;
            }
        }
    }

    window_manager_remove(window);
    check(app_event_unsubscribe(&sub) == ERROR_NONE);
    task_event_group_destruct(&event_group);
    return 0;
}

} // namespace

extern const ::AppManifest manifest = {
    .id = "RfidApp",
    .name = "RFID Reader",
    .category = APP_CATEGORY_SYSTEM,
    .location = { APP_LOCATION_MEMORY, reinterpret_cast<void*>(appMain) }
};

} // namespace tt::app::rfid
