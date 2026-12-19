import CarPlay
import MapKit
import SwiftUI

/// The CarPlay screens, under the driving task entitlement (granted 2026-12-14). They are what
/// Apple was told, so change them only with that in mind: a tab bar of Detector (information),
/// Recent (list) and Nearby (point of interest map), nothing pushed, and an alert when a live ALPR
/// camera is heard while these screens are up. Apple's driving task rules bound the refreshes: data
/// at most every 10 s, map points at most every 60 s. Only ALPR cameras are named; every other type
/// reads "Other device". Pairing, settings and the log stay on the phone. One step past the request
/// (2026-12-14, owner's call): Nearby also pins ALPR cameras the board heard, and, with Settings'
/// "Every alert type on the CarPlay map" on, every type Recent lists.
///
/// Info.plist names this class for CPTemplateApplicationSceneSessionRoleApplication (project.yml).
/// Nothing here runs on the Mac, where no car scene ever connects.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate,
                                  CPTabBarTemplateDelegate, CPPointOfInterestTemplateDelegate {
    private var interface: CPInterfaceController?
    private weak var scene: CPTemplateApplicationScene?
    private var detector: CPInformationTemplate?
    private var recent: CPListTemplate?
    private var nearby: CPPointOfInterestTemplate?
    private var timer: Timer?
    /// What each screen shows now, so a tick that changes nothing spends no refresh.
    private var detectorShown: [String] = []
    private var recentShown: [String] = []
    private var nearbyShown: [String] = []
    private var nearbyAt = Date.distantPast
    private var nearbyIDs: [String] = []
    /// When the driver last opened a camera's card, which any new pins close.
    private var pickedAt = Date.distantPast
    private var lastAlertAt = Date.distantPast
    private var alertedAt: [String: Date] = [:]
    private var ble: BLEManager { .shared }
    private var displayScale: CGFloat = 2
    /// Recent's row images, Nearby's two heard pins, drawn once per connection.
    private var rowPins: (alpr: UIImage?, other: UIImage?) = (nil, nil)

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        interface = interfaceController
        self.scene = scene
        displayScale = interfaceController.carTraitCollection.displayScale
        rowPins = (CarPlayPins.heard(.flockCamera, side: CPListItem.maximumImageSize, scale: displayScale),
                   CarPlayPins.heard(.unknown, side: CPListItem.maximumImageSize, scale: displayScale))
        let detector = CPInformationTemplate(title: "Detector", layout: .leading, items: [], actions: [])
        detector.tabImage = UIImage(systemName: "scope")
        detector.tabTitle = "Detector"
        let recent = CPListTemplate(title: "Recent", sections: [])
        recent.tabImage = UIImage(systemName: "list.bullet.rectangle.fill")
        recent.tabTitle = "Recent"
        let nearby = CPPointOfInterestTemplate(title: "Nearby", pointsOfInterest: [], selectedIndex: NSNotFound)
        nearby.tabImage = UIImage(systemName: "map.fill")
        nearby.tabTitle = "Nearby"   // its title carries the map's status, which the tab would inherit
        nearby.pointOfInterestDelegate = self
        (self.detector, self.recent, self.nearby) = (detector, recent, nearby)
        detectorShown = []; recentShown = []; nearbyShown = []; nearbyAt = .distantPast
        nearbyIDs = []; pickedAt = .distantPast
        refresh()
        let tabs = CPTabBarTemplate(templates: [detector, recent, nearby])
        tabs.delegate = self
        interfaceController.setRootTemplate(tabs, animated: false) { _, _ in }
        timer = Timer.scheduledTimer(withTimeInterval: CarPlayCopy.dataRefresh, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.scene?.activationState != .background else { return }
                self.refresh()
            }
        }
        ble.onLiveALPR = { [weak self] d in MainActor.assumeIsolated { self?.alert(for: d) } }
        ble.carPlayOnScreen = true
    }

    func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        timer?.invalidate()
        timer = nil
        ble.onLiveALPR = nil
        ble.carPlayOnScreen = false
        interface = nil
        (detector, recent, nearby) = (nil, nil, nil)
    }

    /// The scene stays connected while another app has the car screen, so location follows the
    /// screen, not the connection: Nearby needs it only while it can be seen.
    /// Nearby waits for the next tick: location has only just started again, and pins drawn from
    /// the fix of an earlier stop would hold the right ones back for Apple's minute.
    func sceneWillEnterForeground(_ scene: UIScene) {
        ble.carPlayOnScreen = true
        refreshAlerts(now: Date())
        timer?.fireDate = Date() + CarPlayCopy.dataRefresh
    }

    /// An alert left up while another app had the car screen would greet the driver later as if
    /// it were new.
    func sceneDidEnterBackground(_ scene: UIScene) {
        ble.carPlayOnScreen = false
        dismissAlert()
    }

    func tabBarTemplate(_ tabBarTemplate: CPTabBarTemplate, didSelect selectedTemplate: CPTemplate) {}

    /// Required, and deliberately ignored: the pins are the cameras nearest the car, not nearest
    /// wherever the driver pans. A map for finding places is what Apple's rule 6 bars from driving
    /// task apps.
    func pointOfInterestTemplate(_ template: CPPointOfInterestTemplate, didChangeMapRegion region: MKCoordinateRegion) {}

    func pointOfInterestTemplate(_ template: CPPointOfInterestTemplate, didSelectPointOfInterest pointOfInterest: CPPointOfInterest) {
        pickedAt = Date()
    }

    // MARK: - Screens

    private func refresh(now: Date = Date()) {
        refreshAlerts(now: now)
        refreshNearby(now: now)
    }

    /// Detector and Recent.
    private func refreshAlerts(now: Date) {
        let picked = CarPlayCopy.recentRows(ble.detections, refiled: ble.replayRefiledLiveRow)
        func ago(_ d: Detection) -> String { CarPlayCopy.heardAgo(ble.lastSeenDate(for: d.id), now: now) }
        let rows = picked.map { (d: $0, name: CarPlayCopy.rowName($0), ago: ago($0)) }
        let rowText = rows.map { "\($0.name) \u{00B7} \($0.ago)" }
        // A launch builds these screens before the saved alerts are read back, so an empty list
        // is not yet "no alerts".
        let empty = CarPlayCopy.recentEmpty(awaitingUnlock: ble.awaitingUnlock, loading: ble.historyLoading)

        let sample = ble.demoMode ? CarPlayCopy.sampleData : nil
        if let recent, [empty, sample ?? ""] + rowText != recentShown {
            recentShown = [empty, sample ?? ""] + rowText
            recent.emptyViewTitleVariants = [empty]
            let items = rows.map { CPListItem(text: $0.name, detailText: $0.ago,
                                              image: $0.d.type == .flockCamera ? rowPins.alpr : rowPins.other) }
            recent.updateSections(items.isEmpty ? [] : [CPListSection(items: items, header: sample, sectionIndexTitle: nil)])
        }

        if let detector {
            let status = ble.status, radio = radio
            // Until the board reports, alertMode is only the app's default ("on" unless the
            // user picked one), so a locked launch would claim a sound the board may not have.
            let sound = status == nil || status?.isMeshDetect == true ? nil : ble.alertMode == .buzzer
            let items = CarPlayCopy.detectorItems(
                lastALPR: picked.first { $0.type == .flockCamera }.map { CarPlayCopy.lastLine($0, ago: ago($0)) },
                lastOther: picked.first { $0.type != .flockCamera }.map(ago),
                empty: empty,
                beacon: CarPlayCopy.beaconWord(awaitingUnlock: ble.awaitingUnlock, chip: radio.chipLabel,
                                               scanning: radio.isScanning, alprOn: status?.flock ?? true,
                                               sound: sound, volume: status?.volume),
                battery: CarPlayCopy.batteryLine(status?.battery, charging: status?.charging == true,
                                                 advice: ble.batteryAdvice))
            // An action, not a state, so it never reads as the Beacon row's "sound on".
            let turnOn = ble.alertMode != .buzzer
            let button = soundControl ? (turnOn ? "Turn Sound On" : "Turn Sound Off") : nil
            let shown = items.map { "\($0.title)=\($0.detail)" } + [button ?? ""]
            if shown != detectorShown {
                detectorShown = shown
                detector.items = items.map { CPInformationItem(title: $0.title, detail: $0.detail) }
                detector.actions = button.map { title in
                    [CPTextButton(title: title, textStyle: .normal) { [weak self] _ in
                        MainActor.assumeIsolated { self?.setSound(on: turnOn) }
                    }]
                } ?? []
            }
        }
    }

    /// Devices the board heard in the phone map's Recent window (CarPlayCopy.onMap), then the
    /// mapped cameras nearest the car (BLEManager.nearbyCoord, never Core Location's cache, which
    /// can be from yesterday), sharing the 12 pins as CarPlayCopy.nearbyPins says. New pins, and
    /// a cleared map, go up at most every 60 s, Apple's limit; the first pins of a connection, and
    /// a status title, are not held, so a launch that finds the data still loading is not left
    /// empty for a minute.
    private func refreshNearby(now: Date) {
        guard let nearby else { return }
        let alpr = ALPRStore.shared
        let center = ble.nearbyCoord
        let cameras = alpr.enabled ? center.map { alpr.nearest(CarPlayCopy.nearbyLimit, to: $0) } ?? [] : []
        let allTypes = UserDefaults.standard.bool(forKey: CarPlayCopy.allTypesKey)
        let candidates: [CarPlayCopy.HeardPin] = ble.detections.compactMap { d in
            let seen = ble.lastSeenDate(for: d.id)
            guard CarPlayCopy.onMap(d, lastSeen: seen, basis: ble.timeBasis(for: d.id, stamp: seen), now: now,
                                    isDemoMode: ble.demoMode, allTypes: allTypes, refiled: ble.replayRefiledLiveRow(d)),
                  let coord = ble.mapCoordinate(for: d) else { return nil }
            return (d: d, coord: coord, firstSeen: ble.firstSeenDate(for: d.id))
        }
        let (heard, rows) = CarPlayCopy.nearbyPins(heard: candidates, cameras: cameras)
        let title = CarPlayCopy.nearbyTitle(
            enabled: alpr.enabled, loading: alpr.loading || alpr.lastOutcome == nil, noData: alpr.nodes.isEmpty,
            notPublished: alpr.lastOutcome == .notPublished, hasCenter: center != nil, found: cameras.count,
            heard: !heard.isEmpty, locationOff: !ble.locationAuthorized, sample: ble.demoMode)
        // How far each camera is, as the row will say it. Part of what counts as a change, so the
        // distances follow the car, under the same once-a-minute limit as new pins. Only from a
        // fix that says where the car is now (freshCoord): Precise Location off gives fixes about
        // 5 km wide and 20 minutes old, which still pick the nearest cameras but would print a
        // wrong "0.6 mi", so then the rows go without.
        let here = ble.freshCoord.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude) }
        func distance(to c: CLLocationCoordinate2D) -> String? {
            here.map { CarPlayCopy.distance(meters: $0.distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))) }
        }
        let away = rows.map { distance(to: $0.coord) }
        // "3m ago · 0.4 mi", minutes only, since the words can stand for Apple's minute.
        let heardLines = heard.map { h in
            [CarPlayCopy.heardAgo(ble.lastSeenDate(for: h.d.id) ?? now, now: now), distance(to: h.coord)]
                .compactMap { $0 }.joined(separator: " \u{00B7} ")
        }
        let pins = zip(heard, heardLines).map { "\($0.d.id) \($1)" } + zip(rows, away).map { "\($0.id) \($1 ?? "")" }
        let shownPins = nearbyShown.dropFirst()
        guard [title] + pins != nearbyShown else { return }
        let pinsChange = !pins.elementsEqual(shownPins)
        let ids = heard.map(\.d.id) + rows.map(\.id)
        if pinsChange, CarPlayCopy.holdPins(now: now, lastPinsAt: nearbyAt, pickedAt: pickedAt,
                                            sameCameras: ids == nearbyIDs) {
            // Held. Over an empty map the title still goes, so a stale status does not linger.
            if shownPins.isEmpty, nearbyShown.first != title { nearbyShown = [title]; nearby.title = title }
            return
        }
        nearbyShown = [title] + pins
        nearby.title = title
        // A new title alone sends no pins: sending them again would close the driver's open card.
        guard pinsChange else { return }
        nearbyAt = now
        nearbyIDs = ids
        // Short words: the car's list and card cut a line at about 22 characters, which took the
        // phone map's headline down to "Ubiquia · mapped A…".
        let heardPoints = zip(heard, heardLines).map { h, line in
            let name = CarPlayCopy.heardTitle(h.d)
            return CPPointOfInterest(
                location: Self.mapItem(h.coord), title: name, subtitle: line, summary: nil,
                detailTitle: name, detailSubtitle: line, detailSummary: CarPlayCopy.heardSummary,
                pinImage: CarPlayPins.heard(h.d.type, side: CPPointOfInterest.pinImageSize, scale: displayScale),
                selectedPinImage: CarPlayPins.heard(h.d.type, side: CPPointOfInterest.selectedPinImageSize,
                                                    scale: displayScale))
        }
        nearby.setPointsOfInterest(heardPoints + zip(rows, away).map { row, away in
            let name = CarPlayCopy.pinTitle(tier: row.tier, maker: row.maker)
            let facing = CarPlayCopy.facing(cdeg: row.directionCdeg)
            return CPPointOfInterest(
                location: Self.mapItem(row.coord), title: name, subtitle: away, summary: facing,
                detailTitle: name, detailSubtitle: [away, facing].compactMap { $0 }.joined(separator: " \u{00B7} "),
                // The card shows one summary line, cut at about 22 characters (CarPlay Simulator,
                // 2026-12-15), so the credit has it alone: anything after it cut "DeFlock".
                detailSummary: CarPlayCopy.mapCredit,
                pinImage: CarPlayPins.ring(confirmed: row.confirmed, directionCdeg: row.directionCdeg,
                                           side: CPPointOfInterest.pinImageSize, scale: displayScale),
                selectedPinImage: CarPlayPins.ring(confirmed: row.confirmed, directionCdeg: row.directionCdeg,
                                                   side: CPPointOfInterest.selectedPinImageSize, scale: displayScale))
        }, selectedIndex: NSNotFound)
    }

    private static func mapItem(_ c: CLLocationCoordinate2D) -> MKMapItem {
        if #available(iOS 26.0, *) {
            return MKMapItem(location: CLLocation(latitude: c.latitude, longitude: c.longitude), address: nil)
        }
        return MKMapItem(placemark: MKPlacemark(coordinate: c))
    }

    // MARK: - Sound and alerts

    /// The same gate as the Alerts row in Settings: a board session that can take a config write,
    /// on a board that has a buzzer.
    private var soundControl: Bool { ble.hardwareControlsEnabled && ble.status?.isMeshDetect != true }

    private var radio: BeaconRadioPresentation {
        beaconRadioPresentation(connectionState: ble.connectionState, sessionReady: ble.sessionReady,
            isReconnecting: ble.isReconnecting, isDemoMode: ble.demoMode, status: ble.status,
            combinedUpdateRunning: ble.combinedState.isRunning,
            isRebootingForUpdate: ble.isRebootingForUpdate)
    }

    /// A tap in the car is the user's own pick, like a tap on the Alerts row (origin .user). Sound
    /// Off gives back the user's last quiet mode, so Vibrate is not lost to Silent.
    private func setSound(on: Bool) {
        ble.setAlertMode(on ? .buzzer : ble.lastQuietAlertMode, origin: .user)
        refresh()
    }

    private func alert(for d: Detection) {
        let now = Date()
        // Only while beacons is on the car screen: an alert cannot reach the driver in another app.
        guard let interface, scene?.activationState == .foregroundActive, CarPlayCopy.alertDue(d.alertKey, now: now, lastAlertAt: lastAlertAt,
                                                  alertedAt: alertedAt) else { return }
        lastAlertAt = now
        alertedAt = alertedAt.filter { now.timeIntervalSince($0.value) < CarPlayCopy.perDeviceAlertGap }
        alertedAt[d.alertKey] = now
        var actions = [CPAlertAction(title: "OK", style: .cancel) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismissAlert() }
        }]
        if soundControl, ble.alertMode == .buzzer {
            actions.insert(CPAlertAction(title: "Sound Off", style: .default) { [weak self] _ in
                MainActor.assumeIsolated { self?.setSound(on: false); self?.dismissAlert() }
            }, at: 0)
        }
        let template = CPAlertTemplate(titleVariants: [CarPlayCopy.alertTitle(confidence: d.confidence)],
                                       actions: actions)
        Task { @MainActor in
            // presentedTemplate is an IPC read, so it is asked only here, when an alert is due.
            if interface.presentedTemplate != nil { _ = try? await interface.dismissTemplate(animated: false) }
            _ = try? await interface.presentTemplate(template, animated: true)
        }
    }

    private func dismissAlert() {
        interface?.dismissTemplate(animated: true) { _, _ in }
    }
}

/// The CarPlay screens' words and limits, kept apart from the templates so BeaconsTests can pin
/// them (CarPlayTests).
enum CarPlayCopy {
    static let dataRefresh: TimeInterval = 10        // driving task rule: data items
    static let mapRefresh: TimeInterval = 60         // driving task rule: map points
    static let recentLimit = 12                       // some cars show no more list rows
    static let nearbyLimit = 12                       // the most a POI template takes
    static let alertGap: TimeInterval = 10
    static let perDeviceAlertGap: TimeInterval = 600  // DetectionNotifier's per-device cooldown

    static func name(_ type: DeviceType) -> String {
        type == .flockCamera ? DeviceType.flockCamera.inlineLabel : "Other device"
    }

    /// Recent's name for a row: the alert's hedge below a strong match, so the list never says
    /// more than the alert did.
    static func rowName(_ d: Detection) -> String {
        d.type == .flockCamera && d.confidence < 80 ? "Possible ALPR camera" : name(d.type)
    }

    /// Detector's Last ALPR camera, with the same hedge.
    static func lastLine(_ d: Detection, ago: String) -> String {
        d.confidence < 80 ? "\(ago) \u{00B7} possible" : ago
    }

    /// Recent's 12 rows, newest first, with at least half for ALPR cameras when there are that
    /// many, so a busy street of other devices cannot push the one that matters off the list.
    static func recentRows(_ all: [Detection], refiled: (Detection) -> Bool) -> [Detection] {
        let rows = all.filter { inRecent($0, refiled: refiled($0)) }
        let alpr = rows.filter { $0.type == .flockCamera }
        let other = rows.filter { $0.type != .flockCamera }.prefix(recentLimit - min(alpr.count, recentLimit / 2))
        let keep = Set((other + alpr.prefix(recentLimit - other.count)).map(\.id))
        return rows.filter { keep.contains($0.id) }
    }

    /// Settings (Live Mode card): Nearby pins every type Recent lists, not only ALPR cameras.
    static let allTypesKey = "carPlay.mapAllTypes"
    /// How long a heard device stays on the map: the phone map's Recent window.
    static let heardWindow = MapHistoryScope.recentSeconds

    /// A heard device gets a pin if Recent lists it, it is an ALPR camera or the user asked for
    /// every type, and the phone map's Recent scope keeps it (mapScopeIncludes: the last 15
    /// minutes, a clock-read stamp, nothing ahead of the clock; every row in sample data). Its
    /// location is the caller's check.
    static func onMap(_ d: Detection, lastSeen: Date?, basis: TimeBasis, now: Date, isDemoMode: Bool,
                      allTypes: Bool, refiled: Bool) -> Bool {
        inRecent(d, refiled: refiled) && (allTypes || d.type == .flockCamera)
            && mapScopeIncludes(lastSeen: lastSeen, basis: basis, scope: .recent, now: now, isDemoMode: isDemoMode)
    }

    /// The alert's words for an ALPR camera, hedge included, so a pin never claims more than the
    /// alert the driver just saw for it.
    static func heardTitle(_ d: Detection) -> String {
        d.type == .flockCamera ? alertTitle(confidence: d.confidence) : "Other device heard"
    }

    /// No seconds: a pin's words may stand for Apple's minute, and a list that counts seconds
    /// spends a refresh every tick.
    static func heardAgo(_ lastSeen: Date?, now: Date) -> String {
        lastSeen.map { now.timeIntervalSince($0) < 60 } == true ? "just now" : dossierRelativeAgo(lastSeen, now: now)
    }

    typealias HeardPin = (d: Detection, coord: CLLocationCoordinate2D, firstSeen: Date?)

    /// Which heard devices and mapped cameras share the template's 12 pins. Heard ALPR cameras
    /// come before the other types, newest first within each; rows at one spot keep one pin, the
    /// first so ranked (everything heard while the phone stood still sits on the phone's one
    /// fix); and the mapped cameras keep half the pins when there are that many. The heard pins
    /// then show ALPR first and newest first sighting first, an order that hearing them again does
    /// not change: a new order is new pins, which would close the driver's open card.
    static func nearbyPins<Camera>(heard: [HeardPin], cameras: [Camera]) -> (heard: [HeardPin], cameras: [Camera]) {
        var spots = Set<MapPinRules.SpotKey>()
        let rank = { (p: HeardPin) in p.d.type == .flockCamera ? 0 : 1 }
        let shown = (heard.filter { rank($0) == 0 } + heard.filter { rank($0) == 1 })
            .filter { MapPinRules.spotKey($0.coord).map { spots.insert($0).inserted } ?? false }
            .prefix(nearbyLimit - min(cameras.count, nearbyLimit / 2))
            .sorted { a, b in
                (rank(a), -(a.firstSeen?.timeIntervalSince1970 ?? 0), a.d.id)
                    < (rank(b), -(b.firstSeen?.timeIntervalSince1970 ?? 0), b.d.id)
            }
        return (shown, Array(cameras.prefix(nearbyLimit - shown.count)))
    }

    /// Except for a drone's own broadcast, the pin is where the phone was at the strongest
    /// sighting, about 100 m either way, not the device itself.
    static let heardSummary = "about where it was heard"

    /// Recent lists what can sound: never a tracker (the board stays quiet for them), a Desert-mode
    /// ambient device, or an offline replay, unless the row was heard live before it
    /// (`refiled`, BLEManager.replayRefiledLiveRow).
    static func inRecent(_ d: Detection, refiled: Bool = false) -> Bool {
        (!d.isHistory || refiled) && d.type != .tracker && d.type != .nearbyDevice
    }

    /// A partial match is a maybe (a laptop can match at 72), so only a strong one is "heard".
    /// The edge is dossierConfidenceLine's strong band.
    static func alertTitle(confidence: Int) -> String {
        confidence >= 80 ? "ALPR camera heard" : "Possible ALPR camera"
    }

    static func alertDue(_ key: String, now: Date, lastAlertAt: Date, alertedAt: [String: Date]) -> Bool {
        now.timeIntervalSince(lastAlertAt) >= alertGap
            && now.timeIntervalSince(alertedAt[key] ?? .distantPast) >= perDeviceAlertGap
    }

    /// BeaconRadioPresentation's chip, in the car's lowercase. A launch made while the phone was
    /// locked waits for its files before any board connects, so that wins over the chip.
    static func connectionWord(awaitingUnlock: Bool, chip: String) -> String {
        if awaitingUnlock { return waitingForUnlock }
        switch chip {
        case LinkChip.sampleLabel: return sampleData
        case "BT OFF":             return "Bluetooth off"
        case "BT PERMISSION":      return "Bluetooth permission needed"
        default:                   return chip.lowercased()
        }
    }

    static let waitingForUnlock = "waiting for iPhone unlock"

    /// The Beacon row: whether the board is listening and will sound. A board connected with its
    /// radios or its ALPR detector off says so, not a bare "connected" a driver reads as watching.
    /// `sound` nil: no buzzer (a mesh board), or no report yet. At volume 0 a sound that is on is
    /// still silent, so the row says that, as the phone's Alerts row does.
    static func beaconWord(awaitingUnlock: Bool, chip: String, scanning: Bool, alprOn: Bool, sound: Bool?,
                           volume: Int? = nil) -> String {
        let word = connectionWord(awaitingUnlock: awaitingUnlock, chip: chip)
        guard word == "connected" else { return word == "radio fault" ? "connected \u{00B7} radio fault" : word }
        if !scanning { return "connected \u{00B7} radios off" }
        if !alprOn { return "connected \u{00B7} ALPR off" }
        if sound == true, volume == 0 { return "connected \u{00B7} volume 0" }
        return sound.map { "connected \u{00B7} sound \($0 ? "on" : "off")" } ?? word
    }

    /// The app's own charge advice (BatteryAdvice), so the car warns when the phone would.
    static func batteryLine(_ battery: Int?, charging: Bool, advice: BatteryAdvice?) -> String? {
        guard let battery else { return nil }
        let note: String? = charging ? "charging" : advice.map { [.low: "low", .chargeSoon: "charge soon", .chargeNow: "charge now"][$0]! }
        return (["\(battery)%"] + [note].compactMap { $0 }).joined(separator: " \u{00B7} ")
    }

    /// The last of each kind first, each with its own time, so a device still in range cannot hide
    /// the camera that beeped. A locked launch has nothing else to say, so one row.
    static func detectorItems(lastALPR: String?, lastOther: String?, empty: String, beacon: String,
                              battery: String?) -> [(title: String, detail: String)] {
        if beacon == waitingForUnlock { return [("Beacon", beacon)] }
        var items = [(title: "Last ALPR camera", detail: lastAlert(lastALPR, empty: empty) ?? "none yet"),
                     ("Last other device", lastAlert(lastOther, empty: empty) ?? "none yet"),
                     ("Beacon", beacon)]
        if let battery { items.append(("Battery", battery)) }
        return items
    }

    /// `heard`: some pins are devices the board heard, so the list is no longer only mapped cameras.
    static func nearbyTitle(enabled: Bool, loading: Bool, noData: Bool, notPublished: Bool,
                            hasCenter: Bool, found: Int, heard: Bool = false,
                            locationOff: Bool = false, sample: Bool = false) -> String {
        if sample { return sampleData }   // its made-up pins sit among the real cameras
        if !enabled { return "mapped cameras are off" }
        if noData { return loading ? "loading camera data" : notPublished ? "camera data not published yet" : "camera data not loaded" }
        if !hasCenter { return locationOff ? "Location is off" : "waiting for location" }
        if found == 0 { return "no mapped cameras within 200 km" }
        return heard ? "Heard and mapped" : "Mapped cameras"
    }

    static let sampleData = "sample data"
    static let noAlerts = "no alerts yet"

    /// New pins wait out Apple's minute. Pins that only move the distances also wait a minute
    /// after the driver opens a camera's card: any new pins close the card, and passing the
    /// camera back as selectedIndex does not keep it open (both seen in the CarPlay Simulator,
    /// 2026-12-14; CarPlay reports no close, and selectedIndex never follows the driver's taps).
    static func holdPins(now: Date, lastPinsAt: Date, pickedAt: Date, sameCameras: Bool) -> Bool {
        now.timeIntervalSince(lastPinsAt) < mapRefresh
            || (sameCameras && now.timeIntervalSince(pickedAt) < mapRefresh)
    }

    static func recentEmpty(awaitingUnlock: Bool, loading: Bool) -> String {
        awaitingUnlock ? waitingForUnlock : loading ? "loading alerts" : noAlerts
    }

    /// Detector's last rows: the newest of the kind, or why there is none yet. "none yet" only once
    /// the saved alerts are in; a locked launch has not started reading them.
    static func lastAlert(_ first: String?, empty: String) -> String? {
        first ?? (empty == noAlerts ? nil : empty)
    }

    /// A pin's name, short enough that the maker and its hedge survive the car's cut (the longest
    /// maker, "Motorola/Vigilant? camera", loses only the end of "camera"). The same honesty as
    /// ALPRAttribution.headline: a maker without structured attribution keeps its "?", and a
    /// legacy tag is only possible. The dataset's catch-all maker "Other" names no one, and
    /// "Other" in the car means a non-ALPR device, so it reads as a plain ALPR camera.
    static func pinTitle(tier: UInt8, maker: String) -> String {
        if tier == 2 { return "ALPR candidate" }   // the phone map's word (ALPRAttribution.headline)
        if maker.isEmpty || maker == "Other" { return "ALPR camera" }
        return tier == 1 ? "\(maker) camera" : "\(maker)? camera"
    }

    /// Distance the way Apple Maps says it, in the phone's units: "0.3 mi" in the US, "450 m"
    /// elsewhere. (Foundation's road format said "1,600 ft" for 0.3 mi.)
    static func distance(meters: Double, locale: Locale = .current) -> String {
        let f = MKDistanceFormatter()
        f.unitStyle = .abbreviated
        f.locale = locale
        return f.string(fromDistance: meters)
    }

    /// ODbL asks for credit wherever the camera data shows.
    static let mapCredit = "© OpenStreetMap, DeFlock"

    /// "faces NE": the phone's "faces northeast (45°)" runs past what the car shows of a line.
    static func facing(cdeg: UInt16?) -> String? {
        guard let cdeg, cdeg <= 35_999 else { return nil }
        return "faces " + ["N", "NE", "E", "SE", "S", "SW", "W", "NW"][(Int(cdeg) + 2_250) % 36_000 / 4_500]
    }
}

/// The phone map's pins as car pins: a mapped camera's ring (ALPRDot), solid red when confirmed and
/// dashed amber otherwise, with the pointer where a direction is mapped; a heard device's filled
/// pin (MapPin). CarPlay takes a fixed size (40 pt, 48 selected) and draws the image centred on the
/// point.
enum CarPlayPins {
    /// Across, on the phone, of the 14 pt ring and the pointer on both sides (ALPRWedge: 1 pt
    /// into the rim and 8 pt out, so 30), plus a point each side so the tip is not cut.
    static let phoneSpan: CGFloat = 32

    /// Across, on the phone, of the detection pin: its 30 pt disc and the drop shadow under it.
    static let pinSpan: CGFloat = 44

    @MainActor
    static func ring(confirmed: Bool, directionCdeg: UInt16?, side: CGSize, scale: CGFloat) -> UIImage? {
        // The car's POI map stays north up, so the pointer is the mapped bearing itself.
        let wedge = directionCdeg.map { ALPRWedge.screenDegrees(directionCdeg: $0, heading: 0, pitch: 0) }
        return render(ALPRDot(confirmed: confirmed, wedgeDegrees: wedge), span: phoneSpan, side: side, scale: scale)
    }

    /// The phone map's detection pin, still: red with the camera glyph for an ALPR camera, and the
    /// plain grey pin for every other type, which the car names only "Other device".
    @MainActor
    static func heard(_ type: DeviceType, side: CGSize, scale: CGFloat) -> UIImage? {
        render(MapPin(type: type == .flockCamera ? .flockCamera : .unknown, animated: false),
               span: pinSpan, side: side, scale: scale)
    }

    @MainActor
    private static func render(_ view: some View, span: CGFloat, side: CGSize, scale: CGFloat) -> UIImage? {
        let renderer = ImageRenderer(content: view
            .scaleEffect(min(side.width, side.height) / span)
            .frame(width: side.width, height: side.height))
        renderer.scale = scale
        return renderer.uiImage
    }
}
