package tech.acab.app.model

/** What a Desert-mode row most likely is, for its title: "Likely car", "Apple device". null leaves
 *  the row on its name, or on "Unidentified device" when it has none.
 *
 *  TWIN: iOS Models/DesertLabel.swift. The three tables hold the same entries in the same order;
 *  check-signature-drift.py compares them. Keep every pattern inside the syntax ICU and Java read
 *  alike. DISPLAY ONLY: CSV, GPX and the category keys keep DeviceType.label. */
internal object DesertLabel {
    /** The board's own reading of the payload, wire key "k" (AcabDesertKind in the firmware's
     *  detection.h). A number this build doesn't list reads as no code, so newer firmware is safe. */
    val byKind: Map<Int, String> = mapOf(
        1 to "Likely Tesla",
        2 to "AirPods or Beats",
        3 to "Apple device",
        4 to "Find My device",
        5 to "Bluetooth beacon",
        6 to "Likely Android device",
        7 to "Windows PC",
        8 to "Likely watch",
        9 to "Wi-Fi network",
        10 to "Looking for Wi-Fi",
    )

    /** The one kind whose name is NOT its own: a probe request names the network it wants, so a
     *  phone that once joined a car's hotspot would read as the car. */
    const val WANTS_NETWORK = 10

    /** Advertised name or SSID, first match wins. Always "Likely": anyone can set a name. The car
     *  shapes are the ones the carmakers' own hotspots use, digits and all, so that a dealership's
     *  or a charger's network ("Tesla Guest") stays unlabelled. */
    val byName: List<Pair<String, Regex>> = listOf(
        "Likely car" to """^(direct-[a-z0-9]{2}-)?my ?(chevrolet|gmc|buick|cadillac)|^my ?vw \d|^myvolvo|^(chevrolet|gmc|buick|cadillac|honda|acura) ?\d{4}$|^(direct-)?(bmw|mini) ?\d{5}|^audi_mmi_|^porsche_wlan|^mb (hotspot|wlan) ?\d|^mazda[-_][0-9a-f]{4,}|^(toyota|lexus) \w+[-_]|carplay|^nissan_hotspot_|^sync_|^fixd$|^obd(ii|eleven)\b""",
        "Likely dashcam" to """blackvue|viofo|70mai|nextbase|dashcam|garmin dash|vantrue|redtiger|ddpai""",
        "Likely Starlink" to """^starlink""",
        "Likely printer" to """printer|^direct-.*(hp|epson|canon|brother)|officejet|deskjet|laserjet""",
        "Likely tablet" to """\bipad\b|galaxy tab""",
        "Likely watch or fitness band" to """\bwatch(\d|\b)|fitbit|whoop|forerunner|^fenix|^venu |amazfit|^charge \d$|^versa""",
        "Likely speaker or headphones" to """airpods|\bbuds|^jbl |^bose |^le_w[fh]-|^w[fh]-1000|soundcore|jabra|shokz|headphone|earbud|\bspeaker\b|^sonos""",
        "Likely phone" to """iphone|^androidap|galaxy (s|a|z|note)\d|^pixel[ _]?\d|^moto ?[ge]|^oneplus""",
        "Likely TV" to """\btv\b|\broku\b|chromecast|bravia|vizio(tv|cast)""",
        "Likely action camera" to """gopro|insta360|^osmo""",
        "Likely computer" to """macbook|\bimac\b|^desktop-|^laptop-|thinkpad""",
        "Likely smart-home device" to """govee|^gvh\d|ihoment|^dreo|^wyze|lifx|philips hue|^ring[ -]""",
    ).map { (label, pattern) -> label to Regex(pattern, RegexOption.IGNORE_CASE) }

    /** Bluetooth company ID, for a row with no name and no code (every row from firmware before
     *  2.3.0). Apple's is hedged because any iBeacon carries it too, Teslas included: only the
     *  board's code can tell those apart. */
    val byCompany: Map<Int, String> = mapOf(
        0x004C to "Likely Apple device",
        0x0075 to "Likely Samsung device",
        0x0087 to "Likely Garmin device",
        0x05A7 to "Likely speaker or headphones",
        0x009E to "Likely speaker or headphones",
        0x0057 to "Likely speaker or headphones",
    )

    /** Name first (the most specific), then the board's code, then the company ID. */
    fun label(kind: Int?, name: String?, companyId: Int?): String? {
        if (kind != WANTS_NETWORK && !name.isNullOrEmpty())
            byName.firstOrNull { it.second.containsMatchIn(name) }?.let { return it.first }
        return kind?.let { byKind[it] } ?: companyId?.let { byCompany[it] }
    }
}
