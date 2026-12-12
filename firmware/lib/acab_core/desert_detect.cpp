/*
 * ACAB - "Desert mode" catch-all detector implementation. See desert_detect.h.
 */
#include "desert_detect.h"
#include "acab_scanner.h"   // acabSanitizeAscii + acabBleAdvName: clamp attacker-sourced strings on ingest
#include "ble_adv16.h"       // structural AD walk: a 16-bit UUID at its real offset
#include "acab_nvs_toggle.h" // persist the Desert toggle across reboots (NVS)
#include <string.h>
#include <stdio.h>

// OFF by default; a special, opt-in mode.
static AcabNvsToggle gEnabled{"acab-desert", "on", false};

// PERSISTED as of 2026-08-08. Desert was the ONLY detector toggle without NVS, so every reboot
// silently turned it off with nothing in the log to say so. That already voided one drive test,
// and it is fatal to the deploy-and-leave case this mode exists for: a board left at a water
// cache for a week stops recording the moment a brownout resets it, and the owner comes back
// unable to tell "nothing came by" from "the mode switched itself off on day two". Mirrors
// flock/axon/tracker/glasses/netcam exactly.
void desertSetEnabled(bool enabled) { gEnabled.set(enabled); }
bool desertIsEnabled(void) { return gEnabled.on; }

void desertRestoreEnabled(bool defaultEnabled) { gEnabled.restore(defaultEnabled); }

// A locally-administered MAC (bit 1 of the first octet) is a randomized/private
// address - phones rotate these ~every 15 min. A globally-unique OUI means real
// hardware (a vehicle module, IoT device, drone, tag). Complete for 802.11, where a
// randomized MAC must set this bit. Only half the story for BLE, where randomness is
// the address TYPE the controller reports and a resolvable private address leaves
// this bit clear about half the time; desertClassifyBLE reads the type for that.
static inline bool isRandomMac(const uint8_t* m) { return (m[0] & 0x02) != 0; }

// The three BLE labels. A set 0x02 bit is conclusive on its own (no IEEE OUI has it), so
// "randomized MAC" needs either that or the controller's word. "hardware OUI" is only
// claimed when the controller reported PUBLIC: on the dual-radio path the type never
// arrives, and calling those rows "hardware OUI" was wrong for most of them. In the
// 2026-09-02 Santa Barbara drive log (firmware/tools/detection logs/santabarbara.log,
// gitignored), 1,381 of the 1,807 unique BLE addresses carrying that label had top two
// bits 01 or 11, the resolvable-private and static-random ranges. The apps render this
// string verbatim on the row, so it is user-facing copy: lowercase-first, no em-dash.
// WIDTH IS A WIRE CONTRACT: "OUI unknown" is 11 bytes, one under the 12-byte "hardware
// OUI" it replaces, so no Desert live row grows. The live notify can only elide RID
// fields, which a t=7 row never has, so a row that outgrows the iPhone-class 182-byte
// notify cap is a LOST live sighting (acab_ble_service.cpp, gNotifyOverCap); a 20-byte
// draft of this label pushed GPS-stamped rows with mid-length names over that cap.
static const char* bleAddrLabel(const uint8_t* mac, AcabBleAddrType t) {
    if (isRandomMac(mac) || t == ACAB_BLE_ADDR_RANDOM) return "randomized MAC";
    if (t == ACAB_BLE_ADDR_PUBLIC) return "hardware OUI";
    return "OUI unknown";
}

// Tesla's iBeacon UUID, 74278BDA-B644-4520-8F0C-720EAF059935 (trifinite "tempa" talks, 2022; major
// and minor are random). 6,559 addresses across six 2026 drive logs.
static const uint8_t TESLA_IBEACON_UUID[16] = {
    0x74, 0x27, 0x8B, 0xDA, 0xB6, 0x44, 0x45, 0x20, 0x8F, 0x0C, 0x72, 0x0E, 0xAF, 0x05, 0x99, 0x35};

// `p` is Apple manufacturer data past the company ID: a run of [type][length][value] messages.
static AcabDesertKind appleKind(const uint8_t* p, size_t n) {
    if (n >= 18 && p[0] == 0x02 && p[1] == 0x15)
        return memcmp(p + 2, TESLA_IBEACON_UUID, 16) == 0 ? DK_TESLA : DK_IBEACON;
    bool findMyOnly = true;
    for (size_t i = 0; i + 1 < n; i += 2 + (size_t)p[i + 1]) {
        // Proximity pairing, paired form: 25 bytes, prefix 01, a model number whose second byte is
        // 0x20 for every AirPods and Beats model. The encrypted 17-byte form names no model, so it
        // stays a plain Apple device.
        if (p[i] == 0x07 && p[i + 1] == 25 && i + 4 < n && p[i + 2] == 0x01 && p[i + 4] == 0x20)
            return DK_AIRPODS;
        if (p[i] != 0x12) findMyOnly = false;
    }
    return findMyOnly ? DK_FINDMY : DK_APPLE;
}

// Best label the advert payload supports, or DK_NONE. iPhone, iPad, Mac and Watch deliberately share
// DK_APPLE: Nearby Info (0x10) carried an activity code that once singled out a worn Watch, but over
// 38,194 addresses in the 2026 logs all 16 values are equally common, so it now reads as scrambled.
static AcabDesertKind bleKind(const uint8_t* adv, size_t len) {
    if (!adv) return DK_NONE;
    for (size_t i = 0; i + 1 < len; i += 1 + (size_t)adv[i]) {
        const size_t l = adv[i];
        if (l == 0 || i + 1 + l > len) break;
        const uint8_t* v = adv + i + 2;
        const size_t   n = l - 1;
        if (adv[i + 1] == ACAB_AD_MANUFACTURER && n >= 4) {
            const uint16_t cid = (uint16_t)(v[0] | (v[1] << 8));
            if (cid == 0x004C) return appleKind(v + 2, n - 2);
            // Connected Devices beacon (MS-CDP): scenario 1, then the device type, 9 desktop, 15 laptop.
            // Swift Pair accessories share the company ID with another scenario, so they fall through.
            if (cid == 0x0006 && v[2] == 0x01 && (v[3] == 9 || v[3] == 15)) return DK_WINDOWS;
        }
        // GAP appearance: the category is the top 10 bits, 3 = watch.
        if (adv[i + 1] == 0x19 && n == 2 && ((v[0] | (v[1] << 8)) >> 6) == 3) return DK_WATCH;
    }
    return acabAdvHasUuid16(adv, len, 0xFEF3, nullptr) ? DK_ANDROID : DK_NONE;
}

bool desertClassifyBLE(const uint8_t mac[6], const uint8_t* adv, size_t advLen,
                       int rssi, AcabDetection* out, AcabBleAddrType addrType) {
    if (!gEnabled.on) return false;
    acabInit(out, ACAB_NEARBY_DEVICE, SRC_BLE, mac, (int16_t)rssi);
    out->method = M_NONE;
    acabBleAdvName(adv, advLen, out->name, sizeof(out->name));
    // Keep randomAddr in step with the label, through the rule's single owner (detection.h):
    // acabScannerIngestBLE applies it again after the chain for every classified row, and this
    // call makes a record read straight from the classifier (the host test does) agree too.
    acabNoteBleAddrType(out, addrType);
    snprintf(out->detail, sizeof(out->detail), "%s", bleAddrLabel(mac, addrType));
    out->kind = bleKind(adv, advLen);
    return true;   // always matches when enabled - MUST be last in the chain
}

bool desertClassifyWiFi(const uint8_t* frame, size_t len, int rssi, AcabDetection* out) {
    if (!gEnabled.on || !frame || len < 24) return false;
    uint8_t fc = frame[0];   // frame-control octet (type/subtype)
    // Only the "presence" mgmt frames: beacon (0x80), probe-response (0x50),
    // probe-request (0x40). Skip the rest (acks etc.) to keep it to real devices.
    if (fc != 0x80 && fc != 0x50 && fc != 0x40) return false;
    const uint8_t* addr2 = frame + 10;   // transmitter address
    acabInit(out, ACAB_NEARBY_DEVICE, SRC_WIFI, addr2, (int16_t)rssi);
    out->method = M_SSID;

    // SSID IE: beacons/probe-resp put it after a 36-byte header; probe-req after 24.
    size_t ie = (fc == 0x40) ? 24 : 36;
    if (len >= ie + 2 && frame[ie] == 0x00) {         // tag 0 = SSID
        uint8_t sl = frame[ie + 1];
        if (sl > 0 && sl <= 32 && ie + 2 + (size_t)sl <= len) {
            size_t n = sl < sizeof(out->name) ? sl : sizeof(out->name) - 1;
            acabSanitizeAscii(out->name, frame + ie + 2, n, sizeof(out->name));   // clamp SSID on ingest
        }
    }
    snprintf(out->detail, sizeof(out->detail), "%s",
             isRandomMac(addr2) ? "randomized MAC" : "hardware OUI");
    out->kind = fc == 0x40 ? DK_WIFI_CLIENT : DK_WIFI_AP;
    return true;
}
