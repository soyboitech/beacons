import Foundation

/// What a Desert-mode row most likely is, for its title: "Likely car", "Apple device". nil leaves
/// the row on its name, or on "Unidentified device" when it has none.
///
/// TWIN: android model/DesertLabel.kt. The three tables hold the same entries in the same order;
/// check-signature-drift.py compares them. Keep every pattern inside the syntax ICU and Java read
/// alike. DISPLAY ONLY: CSV, GPX and the category keys keep DeviceType.label.
enum DesertLabel {
    /// The board's own reading of the payload, wire key "k" (AcabDesertKind in the firmware's
    /// detection.h). A number this build doesn't list reads as no code, so newer firmware is safe.
    static let byKind: [Int: String] = [
        1: "Likely Tesla",
        2: "AirPods or Beats",
        3: "Apple device",
        4: "Find My device",
        5: "Bluetooth beacon",
        6: "Likely Android device",
        7: "Windows PC",
        8: "Likely watch",
        9: "Wi-Fi network",
        10: "Looking for Wi-Fi",
    ]
    /// The one kind whose name is NOT its own: a probe request names the network it wants, so a
    /// phone that once joined a car's hotspot would read as the car.
    static let wantsNetwork = 10

    /// Advertised name or SSID, first match wins. Always "Likely": anyone can set a name. The car
    /// shapes are the ones the carmakers' own hotspots use, digits and all, so that a dealership's
    /// or a charger's network ("Tesla Guest") stays unlabelled.
    static let byName: [(label: String, pattern: String)] = [
        ("Likely car", #"^(direct-[a-z0-9]{2}-)?my ?(chevrolet|gmc|buick|cadillac)|^my ?vw \d|^myvolvo|^(chevrolet|gmc|buick|cadillac|honda|acura) ?\d{4}$|^(direct-)?(bmw|mini) ?\d{5}|^audi_mmi_|^porsche_wlan|^mb (hotspot|wlan) ?\d|^mazda[-_][0-9a-f]{4,}|^(toyota|lexus) \w+[-_]|carplay|^nissan_hotspot_|^sync_|^fixd$|^obd(ii|eleven)\b"#),
        ("Likely dashcam", #"blackvue|viofo|70mai|nextbase|dashcam|garmin dash|vantrue|redtiger|ddpai"#),
        ("Likely Starlink", #"^starlink"#),
        ("Likely printer", #"printer|^direct-.*(hp|epson|canon|brother)|officejet|deskjet|laserjet"#),
        ("Likely tablet", #"\bipad\b|galaxy tab"#),
        ("Likely watch or fitness band", #"\bwatch(\d|\b)|fitbit|whoop|forerunner|^fenix|^venu |amazfit|^charge \d$|^versa"#),
        ("Likely speaker or headphones", #"airpods|\bbuds|^jbl |^bose |^le_w[fh]-|^w[fh]-1000|soundcore|jabra|shokz|headphone|earbud|\bspeaker\b|^sonos"#),
        ("Likely phone", #"iphone|^androidap|galaxy (s|a|z|note)\d|^pixel[ _]?\d|^moto ?[ge]|^oneplus"#),
        ("Likely TV", #"\btv\b|\broku\b|chromecast|bravia|vizio(tv|cast)"#),
        ("Likely action camera", #"gopro|insta360|^osmo"#),
        ("Likely computer", #"macbook|\bimac\b|^desktop-|^laptop-|thinkpad"#),
        ("Likely smart-home device", #"govee|^gvh\d|ihoment|^dreo|^wyze|lifx|philips hue|^ring[ -]"#),
    ]

    /// Bluetooth company ID, for a row with no name and no code (every row from firmware before
    /// 2.3.0). Apple's is hedged because any iBeacon carries it too, Teslas included: only the
    /// board's code can tell those apart.
    static let byCompany: [Int: String] = [
        0x004C: "Likely Apple device",
        0x0075: "Likely Samsung device",
        0x0087: "Likely Garmin device",
        0x05A7: "Likely speaker or headphones",
        0x009E: "Likely speaker or headphones",
        0x0057: "Likely speaker or headphones",
    ]

    private static let names: [(String, NSRegularExpression)] = byName.map {
        // A pattern that does not compile is a build-time mistake in the table above, and
        // DesertLabelTests walks every entry.
        ($0.label, try! NSRegularExpression(pattern: $0.pattern, options: .caseInsensitive))
    }

    /// Name first (the most specific), then the board's code, then the company ID.
    static func label(kind: Int?, name: String?, companyId: Int?) -> String? {
        if kind != wantsNetwork, let name, !name.isEmpty {
            let all = NSRange(name.startIndex..., in: name)
            if let hit = names.first(where: { $0.1.firstMatch(in: name, range: all) != nil }) { return hit.0 }
        }
        return kind.flatMap { byKind[$0] } ?? companyId.flatMap { byCompany[$0] }
    }
}
