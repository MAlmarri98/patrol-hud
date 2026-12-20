// BLEScanner.swift (WP6). Foreground-only scan for the adapter picker.
import Foundation
import Observation
import CoreBluetooth

struct DiscoveredAdapter: Identifiable, Sendable, Equatable {
    var id: UUID
    var name: String?
    var rssi: Int
    var looksLikeOBD: Bool
}

@MainActor @Observable final class BLEScanner {
    nonisolated static let nameHints = ["OBD", "ELM", "V-LINK", "VEEPEAK", "OBDLINK", "VGATE", "VLINKER"]

    private(set) var devices: [DiscoveredAdapter] = []
    private(set) var isScanning = false

    @ObservationIgnored private var helper: Helper?

    init() {}

    func start() {
        guard helper == nil else { return }
        devices = []
        isScanning = true
        let h = Helper { [weak self] found in
            Task { @MainActor in self?.handle(found) }
        } onStateChange: { [weak self] scanning in
            Task { @MainActor in self?.isScanning = scanning }
        }
        helper = h
    }

    func stop() {
        helper?.stop()
        helper = nil
        isScanning = false
    }

    private func handle(_ d: DiscoveredAdapter) {
        if let i = devices.firstIndex(where: { $0.id == d.id }) {
            devices[i] = d
        } else {
            devices.append(d)
        }
        // OBD-looking first, then strongest signal.
        devices.sort { a, b in
            if a.looksLikeOBD != b.looksLikeOBD { return a.looksLikeOBD }
            return a.rssi > b.rssi
        }
    }

    /// Owns the CBCentralManager (no restore identifier: scanning is foreground-only and distinct from the session's central).
    private final class Helper: NSObject, CBCentralManagerDelegate, @unchecked Sendable {
        private let queue = DispatchQueue(label: "patrolhud.ble.scan")
        private var central: CBCentralManager?
        private let onFound: @Sendable (DiscoveredAdapter) -> Void
        private let onStateChange: @Sendable (Bool) -> Void

        init(onFound: @escaping @Sendable (DiscoveredAdapter) -> Void,
             onStateChange: @escaping @Sendable (Bool) -> Void) {
            self.onFound = onFound
            self.onStateChange = onStateChange
            super.init()
            central = CBCentralManager(delegate: self, queue: queue)
        }

        func stop() {
            queue.async { [central] in central?.stopScan() }
        }

        func centralManagerDidUpdateState(_ central: CBCentralManager) {
            if central.state == .poweredOn {
                central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
                onStateChange(true)
            } else {
                onStateChange(false)
            }
        }

        func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                            advertisementData: [String: Any], rssi RSSI: NSNumber) {
            let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
            let upper = name?.uppercased() ?? ""
            let looks = BLEScanner.nameHints.contains { upper.contains($0) }
            onFound(DiscoveredAdapter(id: peripheral.identifier, name: name, rssi: RSSI.intValue, looksLikeOBD: looks))
        }
    }
}
