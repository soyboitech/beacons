// Host regression test for the connect gate's bond lookup (peer_bond.h).
//
// The gate may call a peer known only if NimBLE finds that peer's keys.
#include <cstdint>
#include <cstdio>
#include <cstring>

struct ble_addr_t { uint8_t type; uint8_t val[6]; };
struct ble_store_key_sec { ble_addr_t peer_addr; uint8_t idx = 0xFF; };   // idx: matches to skip
struct ble_store_value_sec { ble_addr_t peer_addr; };

static const ble_addr_t PHONE = { 0, { 0x01, 0x53, 0x00, 0x5E, 0x00, 0x00 } };
static bool gPaired = true;

static int ble_addr_cmp(const ble_addr_t* a, const ble_addr_t* b) { return memcmp(a, b, sizeof *a); }
static int ble_store_read_peer_sec(const ble_store_key_sec* key, ble_store_value_sec* out) {
    const ble_addr_t zero{};
    if (!gPaired || key->idx || (ble_addr_cmp(&key->peer_addr, &zero) && ble_addr_cmp(&key->peer_addr, &PHONE))) return 5;
    out->peer_addr = PHONE;
    return 0;
}

#if defined(__GNUC__) && !defined(__clang__)
#pragma GCC diagnostic ignored "-Wclass-memaccess"   // the header clears the key with memset
#endif
#include "../../lib/acab_core/peer_bond.h"

static int gFail = 0, gRun = 0;
static void chk(const char* name, bool got, bool want) {
    gRun++; if (got != want) gFail++;
    printf("  %-58s %s\n", name, got == want ? "PASS" : "**FAIL**");
}

int main() {
    printf("\n=== the connect gate's bond lookup ===\n");
    chk("the paired phone is known", acabPeerBonded(&PHONE), true);
    bool other = false;
    for (size_t i = 0; i < sizeof PHONE; i++) {
        ble_addr_t near = PHONE;
        reinterpret_cast<uint8_t*>(&near)[i] ^= 1;
        other |= acabPeerBonded(&near);
    }
    chk("an address that differs in any one part is not", other, false);
    const ble_addr_t zero{};
    chk("nor is the all-zero address", acabPeerBonded(&zero), false);
    chk("which is nobody's", acabNobody(&zero), true);
    bool nobody = acabNobody(&PHONE);
    for (size_t i = 0; i < sizeof zero; i++) {
        ble_addr_t near = zero;
        reinterpret_cast<uint8_t*>(&near)[i] ^= 1;
        nobody |= acabNobody(&near);
    }
    chk("an address with any one part set is somebody's", nobody, false);
    gPaired = false;
    chk("without a bond the phone is a stranger", acabPeerBonded(&PHONE), false);
    printf("\n%s: %d checks, %d failed\n", gFail ? "FAIL" : "OK", gRun, gFail);
    return gFail != 0;
}
