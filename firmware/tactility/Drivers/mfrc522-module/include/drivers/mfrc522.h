#pragma once

#include <stdint.h>
#include <stdbool.h>
#include <tactility/device.h>

#ifdef __cplusplus
extern "C" {
#endif

// Reads the UID of a card in the reader's field.
// Returns true if a card was read successfully, false otherwise.
// uid_out must be at least 10 bytes: MIFARE Classic answers with 4, NTAG and Ultralight with 7.
// len will be set to the length of the read UID.
bool mfrc522_read_uid(struct Device* dev, uint8_t* uid_out, size_t* len);

// The kind of tag in the field, worked out from its SAK and ATQA.
typedef enum {
    MFRC522_CARD_UNKNOWN,
    MFRC522_CARD_MIFARE_CLASSIC_1K,
    MFRC522_CARD_MIFARE_CLASSIC_4K,
    MFRC522_CARD_MIFARE_MINI,
    MFRC522_CARD_MIFARE_UL_NTAG,   // ISO 14443 Type 2: Ultralight / NTAG21x
    MFRC522_CARD_ISO14443_4,       // DESFire and other ISO 14443-4 cards: locked without their keys
} Mfrc522CardType;

#define MFRC522_DUMP_MAX_BYTES 176

// A full read of one tag: identity, and whatever data its standard keys expose.
typedef struct {
    uint8_t uid[10];
    size_t uid_len;              // 4, 7 or 10
    uint8_t atqa[2];
    uint8_t sak;
    Mfrc522CardType type;

    bool ndef_present;           // an NDEF Text record was found
    char ndef_text[128];         // NUL-terminated, valid only when ndef_present

    // Raw dump of readable memory. For Type 2 tags these are pages (block_size 4); for MIFARE
    // Classic they are data blocks read with the standard keys (block_size 16). dump_len is 0 for
    // ISO 14443-4 cards, which answer only their UID without authentication.
    uint16_t dump_len;
    uint8_t dump_block_size;
    uint8_t dump_first_block;    // page/block number the dump starts at
    uint8_t dump[MFRC522_DUMP_MAX_BYTES];
} Mfrc522CardInfo;

// Reads a card in the field in one pass: UID, type, readable memory and, when present, an NDEF
// Text record. Returns true if a tag answered and was selected (even if its memory was locked).
bool mfrc522_read_card(struct Device* dev, Mfrc522CardInfo* info);

// Reads the first NDEF Text record from an NTAG, Ultralight, or NFC Forum-formatted
// MIFARE Classic 1K tag using the standard MAD and NDEF application keys.
// Returns true and writes NUL-terminated UTF-8 to out, which must be large enough for the text.
// Returns false when no tag is present, the tag is not NDEF-formatted, or it holds no Text record.
// out_tag_present, when given, distinguishes those: it is set true whenever a tag answered and was
// selected, so a caller can tell an empty field from a tag it could not read.
bool mfrc522_read_ndef_text(struct Device* dev, char* out, size_t out_size, bool* out_tag_present);

#ifdef __cplusplus
}
#endif
