// Host test: the REAL handleDetection, sinkTask and owner-session functions of acab_scanner.cpp,
// over the real det_log.cpp. The scanner as a whole needs the radios, so run.sh cuts these functions
// out of the live source into acab_scanner_cut.inc at run time, and fails when a marker it cuts by is
// gone.
//
// What it guards: ACAB_NEARBY_DEVICE and ACAB_NETCAM rows leave only on their `new` edge, so a
// wasted edge hid the device from the app for as long as it kept transmitting. For every type, an
// edge spent on a row refused between two owner sessions meant the board never beeped.
#include <algorithm>
#include <atomic>
#include <map>
#include <Arduino.h>
#include <Preferences.h>
#include <esp_partition.h>
#include <esp_system.h>
#include <freertos/queue.h>
#include <freertos/semphr.h>
#include "acab_ble_service.h"
#include "acab_scanner.h"
#include "dedup_evict.h"
#include "dedup_key.h"
#include "det_log.h"
#include "focus_gate.h"
#include "host_check.h"
#include "sink_claim.h"

class NimBLEScan;
#ifndef ESP_OK
#define ESP_OK 0
#endif
static int  esp_task_wdt_add(void*) { return ESP_OK; }
static void esp_task_wdt_reset() {}
static int64_t esp_timer_get_time() { return (int64_t)millis() * 1000; }

// sinkTask never returns, so an empty queue throws it out: drain() runs it until then.
struct QueueEmpty {};
static BaseType_t receiveOrThrow(QueueHandle_t q, void* out, TickType_t wait) {
    if (acabHostQueueDepth(q) == 0) throw QueueEmpty{};
    return xQueueReceive(q, out, wait);
}
#define xQueueReceive receiveOrThrow
static bool connected = false;   // encrypted and bonded (gConnected)
static bool listening = false;   // subscribed: a notify sent before this reaches nobody
bool acabBleClientConnected() { return connected; }
bool acabBleGetPhoneGps(double*, double*, uint32_t, uint32_t*) { return false; }
bool acabBleGetLastPhoneGps(double*, double*, uint32_t, uint32_t*) { return false; }
#include "acab_scanner_cut.inc"
#undef xQueueReceive

static std::map<uint32_t, int> shown, beeps, perSecond;   // by device number; by second
static void sink(const AcabDetection& d, bool isNew) {
    const uint32_t n = d.mac[4] << 8 | d.mac[5];
    if (listening) { shown[n]++; perSecond[millis() / 1000]++; }
    if (isNew) beeps[n]++;   // alertsSignal makes no sound or light without isNew
}
static void drain() { try { sinkTask(nullptr); } catch (QueueEmpty&) {} }
static void hear(AcabDeviceType type, uint32_t n) {
    const uint8_t mac[6] = {0x00, 0x11, 0x22, 0x33, (uint8_t)(n >> 8), (uint8_t)n};
    AcabDetection d;
    acabInit(&d, type, SRC_WIFI, mac, -50);
    handleDetection(d);
}
// Devices 1..nearby and network camera 99 advertise every 200 ms from `from` until `to`.
static void onAir(uint32_t from, uint32_t to, uint32_t nearby) {
    for (uint32_t t = from; t < to; t += 200) {
        acabHostSetMillis(t);
        for (uint32_t n = 1; n <= nearby; n++) { hear(ACAB_NEARBY_DEVICE, n); drain(); }
        hear(ACAB_NETCAM, 99); drain();
    }
}
static void authBegin() { acabScannerBlockCaptureForOwnerSession(); }
static void authEnd()   { connected = true; acabScannerAdmitCaptureForOwnerSession(); }
static void sync()      { listening = true; acabScannerOweFirehoseRows(); }
static void disconnect() {
    volatile bool blocked = true;
    acabScannerBlockCaptureForOwnerSession();
    connected = listening = false;
    acabScannerReArmCapture(&blocked);
}
static void reset() {
    Preferences::wipeAll();
    acabHostPartitionReset(8192);
    detLogHostResetRuntime();
    acabHostSetMillis(1000);
    detLogBegin(true);
    for (auto& e : gDedup) e = DedupEntry{};
    for (auto& b : gDedupBucket) b = -1;
    gSinkQ = xQueueCreate(ACAB_SINK_Q_LEN, sizeof(SinkItem));
    gSink = sink;
    gPendingAdmissionEpoch = 0;
    gAdmissionEpoch = detLogAdvanceCaptureEpoch();
    connected = listening = false;
    shown.clear(); beeps.clear(); perSecond.clear();
}
// How many devices have exactly `count` in `m`.
static long with(const std::map<uint32_t, int>& m, int count) {
    return std::count_if(m.begin(), m.end(), [count](const auto& kv) { return kv.second == count; });
}

int main() {
    printf("\n== scanner: firehose rows reach the phone, once and silently ==\n\n");

    reset(); authBegin(); authEnd(); sync();
    onAir(5000, 15000, 60);
    chkInt("61 devices against the cap: each shown once", with(shown, 1), 61);
    chkInt("...and each beeps once", with(beeps, 1), 61);
    int busiest = 0;
    for (const auto& kv : perSecond) busiest = std::max(busiest, kv.second);
    chkInt("...at no more than 20 rows a second", busiest, ACAB_DESERT_MAX_NOTIFY_PER_SEC);

    reset(); authBegin(); authEnd(); sync();
    acabHostSetMillis(5000);
    for (uint32_t n = 1; n <= 20; n++) { hear(ACAB_NEARBY_DEVICE, n); drain(); }
    hear(ACAB_NETCAM, 99); drain();
    chkInt("a network camera arriving in a full second waits", shown[99], 0);
    onAir(5100, 9000, 0);
    chkInt("...and is shown once the next second opens", shown[99], 1);

    reset();
    onAir(2000, 5000, 10);
    chkInt("on air with no phone: each beeps once", with(beeps, 1), 11);
    authBegin(); authEnd(); sync();
    onAir(5000, 10000, 10);
    chkInt("a phone starts listening: each shown once", with(shown, 1), 11);
    chkInt("...with no second beep", with(beeps, 1), 11);
    disconnect(); authBegin(); authEnd(); sync();
    onAir(10000, 15000, 10);
    chkInt("a reconnect is sent each of them once more", with(shown, 2), 11);
    chkInt("...still with no second beep", with(beeps, 1), 11);

    reset(); authBegin(); authEnd();
    onAir(5000, 5600, 10);
    chkInt("between authentication and subscription nobody hears", (long)shown.size(), 0);
    sync();
    onAir(5600, 9000, 10);
    chkInt("...and once subscribed each is shown once", with(shown, 1), 11);

    reset();
    onAir(2000, 3000, 0);
    authBegin(); authEnd(); sync();
    for (uint32_t n = 1; n <= ACAB_SINK_Q_LEN - ACAB_SINK_Q_RESERVE; n++) hear(ACAB_FLOCK_CAMERA, n);
    hear(ACAB_NETCAM, 99); drain();
    chkInt("an owed row refused by a full queue is not sent", shown[99], 0);
    onAir(3000, 5000, 0);
    chkInt("...and goes out on a later sighting", shown[99], 1);
    chkInt("...with no second beep", beeps[99], 1);

    reset(); authBegin();
    hear(ACAB_FLOCK_CAMERA, 7); drain();
    chkInt("a camera first heard while a phone connects: row dropped", beeps[7], 0);
    authEnd();
    for (int i = 0; i < 5; i++) { hear(ACAB_FLOCK_CAMERA, 7); drain(); }
    chkInt("...and the board beeps once when it is heard again", beeps[7], 1);
    acabScannerBlockCaptureForOwnerSession();   // the same window, on the way out
    hear(ACAB_FLOCK_CAMERA, 8); drain();
    disconnect();
    for (int i = 0; i < 5; i++) { hear(ACAB_FLOCK_CAMERA, 8); drain(); }
    chkInt("...and the same while a phone disconnects", beeps[8], 1);

    printf(failures ? "\n  REGRESSION DETECTED (%d)\n\n" : "\n  all good (%d failures)\n\n", failures);
    return failures ? 1 : 0;
}
