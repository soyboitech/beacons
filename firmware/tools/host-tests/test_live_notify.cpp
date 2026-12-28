// Host test: a live row too long for a link with 185-byte packets (182 usable) still reaches the
// phone. It gives up the phone's own fix, or on a drone the operator ID, instead of being skipped,
// which left the board beeping and the app showing nothing.
//
// WHAT RUNS: the real notifyCap, serializeDetection and acabBleNotifyDetection. run.sh cuts them
// out of acab_ble_service.cpp into live_notify_cut.inc, so this cannot drift from the firmware,
// and builds against the real ArduinoJson, because the byte counts are the whole point.
#include <Arduino.h>
#include <ArduinoJson.h>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <string>
#include <vector>
#include "detection.h"
#include "detect_elide.h"
#include "host_check.h"

// ---- what the three functions need from the rest of acab_ble_service.cpp ----
#define ACAB_NIMBLE2 0
struct HostAlloc : ArduinoJson::Allocator {       // the firmware's pool, as plain malloc
    void* allocate(size_t n) override { return malloc(n); }
    void deallocate(void* p) override { free(p); }
    void* reallocate(void* p, size_t n) override { return realloc(p, n); }
};
struct JsonPoolLock { ArduinoJson::Allocator* alloc() { static HostAlloc a; return &a; } };
enum : uint8_t { HIST_TRIM_NONE = 0, HIST_TRIM_NEW, HIST_TRIM_ANCHOR, HIST_TRIM_NAME, HIST_TRIM_FIX, HIST_TRIM_ID, HIST_TRIM_MAX };
static size_t serializeMinimalReplay(const AcabDetection&, const char*, char*, size_t, uint32_t, uint32_t, uint32_t, uint32_t) { return 0; }
static const size_t NOTIFY_MAX = 500;
static volatile uint16_t gPeerMtu = 185;
struct HostChar {                       // stands in for the Detections characteristic
    std::vector<std::string> sent; std::string val;
    void setValue(uint8_t* b, size_t n) { val.assign((const char*)b, n); }
    void notify() { sent.push_back(val); }
};
static HostChar gHostChar; static HostChar* gDetChar = &gHostChar; static bool gConnected = true;
static std::atomic<uint32_t> gNotifyElided{0}, gNotifyOverCap{0};
struct NotifyLock { bool locked = true; };
#include "live_notify_cut.inc"

static void ok(const char* name, bool cond) {
    printf("  %-66s %s\n", name, cond ? "PASS" : "**FAIL**");
    if (!cond) failures++;
}
static AcabDetection row(AcabDeviceType t, AcabSource s, AcabMethod m, uint8_t conf, const char* name,
                         const char* detail, uint16_t n) {
    const uint8_t mac[6] = {0x00, 0x11, 0x22, 0x33, 0x44, 0x55};
    AcabDetection d; acabInit(&d, t, s, mac, -67);
    d.method = m; d.confidence = conf; d.count = n;
    snprintf(d.name, sizeof d.name, "%s", name); snprintf(d.detail, sizeof d.detail, "%s", detail);
    return d;
}
// handleDetection stamps the phone's fix on every non-drone row, at any age (acab_scanner.cpp).
static AcabDetection withFix(AcabDetection d, uint32_t ageMs) {
    d.lat = 34.4208312345; d.lon = -119.6981912345; d.gpsAgeMs = ageMs; return d;
}
// One notify on a link with this MTU. Empty when the board sent nothing.
static std::string notify(const AcabDetection& d, bool isNew, uint16_t mtu = 185) {
    gPeerMtu = mtu;
    const size_t before = gHostChar.sent.size();
    acabBleNotifyDetection(d, isNew);
    return gHostChar.sent.size() > before ? gHostChar.sent.back() : std::string();
}
static std::string full(const AcabDetection& d, bool isNew) {
    char b[512]; const size_t n = serializeDetection(d, isNew, b, sizeof b, false, 0, 0, 0, 0, ACAB_ELIDE_NONE);
    return std::string(b, n);
}
// The row reached the phone: whole JSON, inside the cap, the alert content intact, no phone fix.
static void reachesWithoutFix(const char* what, const AcabDetection& d, bool isNew) {
    const std::string j = notify(d, isNew);
    JsonDocument doc;
    const bool parsed = !j.empty() && j.size() <= 182 && !deserializeJson(doc, j);
    const bool content = parsed && std::string(doc["name"] | "") == d.name &&
                         std::string(doc["det"] | "") == d.detail && doc["n"] == d.count &&
                         doc["new"] == isNew && doc["t"] == (int)d.type;
    const bool noFix = parsed && doc["lat"].isNull() && doc["lon"].isNull() && doc["gage"].isNull();
    ok(what, parsed && content && noFix);
}

int main() {
    printf("live notify on a link with 185-byte packets (182 usable)\n");

    // 1. A row that fits is not touched: it keeps the fix and its age.
    {
        const AcabDetection d = withFix(row(ACAB_AXON_BODYCAM, SRC_BLE, M_OUI, 45, "", "Motorola Solutions OUI", 65535), 14000);
        const uint32_t elided = gNotifyElided;
        ok("a row that fits goes out whole, fix and age included", notify(d, false) == full(d, false) && gNotifyElided == elided);
    }
    // 2. A row the ladder can fit still keeps its fix (only cid goes), as before.
    {
        AcabDetection d = withFix(row(ACAB_GLASSES, SRC_BLE, M_MFG_ID, 45, "", "Meta: possible recording glasses or Quest", 1), 5000);
        d.companyId = 0x01AB;
        JsonDocument doc; const std::string j = notify(d, true);
        ok("a row the ladder fits keeps lat, lon and gage", !j.empty() && !deserializeJson(doc, j) &&
           doc["cid"].isNull() && !doc["lat"].isNull() && !doc["lon"].isNull() && doc["gage"] == 5);
    }
    // 3. The rows such a link never carried while the phone shared its location.
    {
        AcabDetection hub = withFix(row(ACAB_NETCAM, SRC_WIFI, M_SSID, 88, "NTGR_VMB_0123456789", "Arlo base station", 1), 5000);
        hub.channel = 11;
        reachesWithoutFix("Arlo hub, first row", hub, true);
        hub.count = 240; hub.gpsAgeMs = 45000;
        reachesWithoutFix("Arlo hub, row sent again after a sync", hub, false);
        AcabDetection probe = withFix(row(ACAB_FLOCK_CAMERA, SRC_WIFI, M_PROBE, 72, "Flock-A1B2C3D4E5F6", "probing for a Flock network", 1), 5000);
        probe.channel = 11;
        reachesWithoutFix("station probing for a Flock network", probe, true);
        AcabDetection meta = withFix(row(ACAB_GLASSES, SRC_BLE, M_MFG_ID, 45, "", "Meta: possible recording glasses or Quest", 100), 1200000);
        meta.companyId = 0x01AB;
        reachesWithoutFix("Meta glasses, sighting 100, phone still for 20 minutes", meta, false);
        reachesWithoutFix("Utility body cam, sighting 100, fix 10 s old",
                          withFix(row(ACAB_AXON_BODYCAM, SRC_BLE, M_NAME, 85, "BodyWorn Remote", "Utility BodyWorn", 100), 10000), false);
        AcabDetection axon = withFix(row(ACAB_AXON_BODYCAM, SRC_BLE, M_SERVICE_DATA, 75, "X81234567", "Axon Bluetooth ID", 1), 5000);
        snprintf(axon.id, sizeof axon.id, "X81234567");
        reachesWithoutFix("Axon body cam with its serial and a name", axon, true);
        AcabDetection nearby = withFix(row(ACAB_NEARBY_DEVICE, SRC_BLE, M_NONE, 0, "[TV] Samsung 7 Series (55) Living Room", "randomized MAC", 120), 45000);
        nearby.companyId = 0x0075; nearby.kind = DK_WATCH;
        reachesWithoutFix("Desert row, 38-character name", nearby, false);
    }
    // 4. The widest real rows: every name length, old fix, top count. All reach the phone, the
    //    name is never cut, and gage never travels without the coordinate it describes.
    {
        bool all = true, together = true;
        for (uint32_t ageMs : {500u, 5000u, 45000u, 1200000u, 4000000000u}) {
            for (int len = 0; len <= 39; len++) {
                AcabDetection d = withFix(row(ACAB_AXON_BODYCAM, SRC_BLE, M_SERVICE_DATA, 75, "", "Axon Bluetooth ID", 65535), ageMs);
                d.lat = -34.4208312345; d.rssi = -128; d.companyId = 0x034D;
                snprintf(d.id, sizeof d.id, "X81234567");
                memset(d.name, 'A', len);
                JsonDocument doc; const std::string j = notify(d, false);
                if (j.empty() || j.size() > 182 || deserializeJson(doc, j) || std::string(doc["name"] | "") != d.name) all = false;
                if (doc["lat"].isNull() != doc["gage"].isNull() || doc["lat"].isNull() != doc["lon"].isNull()) together = false;
            }
        }
        ok("widest body-cam row reaches the phone at every name length", all);
        ok("lat, lon and gage leave together or not at all", together);
    }
    // 5. A drone keeps the aircraft's position and gives up the operator ID.
    {
        const uint8_t mac[6] = {0x60, 0x60, 0x1f, 0x12, 0x34, 0x56};
        AcabDetection d; acabInit(&d, ACAB_DRONE, SRC_REMOTEID, mac, -67); d.method = M_REMOTE_ID; d.confidence = 99;
        snprintf(d.id, sizeof d.id, "1581F5FKD229C00A1234"); snprintf(d.detail, sizeof d.detail, "op FRA1234567890abcdefg");
        d.lat = -34.4208312; d.lon = -119.6981912; d.altitude = 1250; d.pilotLat = -34.4201111; d.pilotLon = -119.6979999;
        d.pilotAlt = 35; d.speedH = 12; d.speedV = 1; d.heading = 270; d.heightAGL = 80; d.ridStatus = 2; d.count = 65535;
        const uint32_t over = gNotifyOverCap, elided = gNotifyElided;
        JsonDocument doc; const std::string j = notify(d, false);
        ok("drone with a 20-character operator ID reaches the phone", !j.empty() && j.size() <= 182 && !deserializeJson(doc, j));
        ok("  with its serial, position and altitude", std::string(doc["id"] | "") == d.id &&
           fabs((doc["lat"] | 0.0) - d.lat) < 1e-6 && fabs((doc["lon"] | 0.0) - d.lon) < 1e-6 && doc["alt"] == 1250);
        ok("  without the operator ID", doc["det"].isNull());
        ok("  counted as shortened, not as lost", gNotifyElided == elided + 1 && gNotifyOverCap == over);
    }
    // 6. A link with room (MTU 512) gets every field of the same rows.
    {
        AcabDetection hub = withFix(row(ACAB_NETCAM, SRC_WIFI, M_SSID, 88, "NTGR_VMB_0123456789", "Arlo base station", 240), 45000);
        hub.channel = 11;
        ok("the same row on a link with MTU 512 is sent whole", notify(hub, false, 512) == full(hub, false));
    }
    // 7. THE LIMIT, on purpose. A name that is all quote marks doubles on the wire and still does not
    //    fit, nor does a plain one over 33 characters beside the longest detail (at the widest signal,
    //    count and flag). No real device was seen with either; the row is skipped and counted.
    {
        AcabDetection m = withFix(row(ACAB_GLASSES, SRC_BLE, M_MFG_ID, 45, "", "Meta: possible recording glasses or Quest", 65535), 5000);
        m.rssi = -128; m.companyId = 0x01AB;
        memset(m.name, 'A', 33);
        reachesWithoutFix("Meta glasses with a 33-character name", m, false);
        m.name[33] = 'A';
        const uint32_t before = gNotifyOverCap;
        ok("  a 34-character one is skipped, and counted", notify(m, false).empty() && gNotifyOverCap == before + 1);
        AcabDetection d = withFix(row(ACAB_NEARBY_DEVICE, SRC_BLE, M_NONE, 0, "", "randomized MAC", 1), 5000);
        memset(d.name, '"', 39);
        const uint32_t over = gNotifyOverCap;
        ok("a 39-quote name is still skipped, and counted", notify(d, true).empty() && gNotifyOverCap == over + 1);
    }
    // 8. Before the MTU exchange (23) nothing fits and nothing is sent.
    {
        const AcabDetection d = withFix(row(ACAB_FLOCK_CAMERA, SRC_BLE, M_NAME, 80, "FS Ext Battery", "", 1), 5000);
        ok("nothing is sent at the default MTU of 23", notify(d, true, 23).empty());
    }
    // 9. A row that gave up the phone's fix has room again: cid, ch and k come back when they fit.
    {
        AcabDetection hub = withFix(row(ACAB_NETCAM, SRC_WIFI, M_SSID, 65, "ARLO_VMB_1234567890", "Arlo base station", 1), 5000);
        hub.channel = 11;
        const std::string j = notify(hub, true);
        ok("a hub that gave up the fix keeps its Wi-Fi channel",
           j.find("\"ch\":11") != std::string::npos && j.find("\"lat\":") == std::string::npos);
        AcabDetection dev = withFix(row(ACAB_NEARBY_DEVICE, SRC_BLE, M_NONE, 0, "Bose QuietComfort Ultra 2", "randomized MAC", 1), 5000);
        dev.kind = DK_APPLE; dev.companyId = 0x009E;
        const std::string k = notify(dev, true);
        ok("a Desert row that gave up the fix keeps its kind and company ID",
           k.find("\"k\":3") != std::string::npos && k.find("\"cid\":158") != std::string::npos && k.size() <= 182);
    }
    printf("%d failed\n", failures);
    return failures ? 1 : 0;
}
