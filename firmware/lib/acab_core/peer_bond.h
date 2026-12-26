/*
 * ACAB - does the board hold a bond for this peer? The connect gate's `known` (pair_window.h), and
 * asked before a bond is replaced.
 *
 * It asks as the library's own repeat-pairing check does (ble_sm_read_bond): the peer's keys, under
 * exactly this address. The gate and the library must never disagree about who is known.
 *
 * Include it after NimBLE's headers.
 */
#ifndef ACAB_PEER_BOND_H
#define ACAB_PEER_BOND_H

#include <stdbool.h>
#include <string.h>

// The all-zero address: no phone has it.
static inline bool acabNobody(const ble_addr_t* peer) {
    ble_addr_t zero;
    memset(&zero, 0, sizeof zero);
    return ble_addr_cmp(peer, &zero) == 0;
}

static inline bool acabPeerBonded(const ble_addr_t* peer) {
    struct ble_store_key_sec key;
    struct ble_store_value_sec bond;
    memset(&key, 0, sizeof key);
    key.peer_addr = *peer;
    return !acabNobody(peer) && ble_store_read_peer_sec(&key, &bond) == 0;
}

#endif // ACAB_PEER_BOND_H
