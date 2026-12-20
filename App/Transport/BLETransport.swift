// BLETransport.swift (WP6). CoreBluetooth ELM327 transport with state restoration.
// All CoreBluetooth work and all mutable state live on `queue`; the class is therefore @unchecked Sendable.
import Foundation
import CoreBluetooth
import PIDDecoding
import ELM327
import VehicleState

final class BLETransport: NSObject, OBDTransport, @unchecked Sendable {
    static let restoreIdentifier = "patrolhud.central"

    let states: AsyncStream<TransportState>
    let inbound: AsyncStream<[UInt8]>

    private let statesContinuation: AsyncStream<TransportState>.Continuation
    private let inboundContinuation: AsyncStream<[UInt8]>.Continuation
    private let queue = DispatchQueue(label: "patrolhud.ble")
    private let adapter: AdapterRecord?
    /// False for short-lived diagnostic transports: they must not share the app's restore identifier.
    private let restoresState: Bool

    /// Called on the BLE queue when the serial characteristics are (re)discovered; AppModel persists it.
    var onAdapterResolved: (@Sendable (AdapterRecord) -> Void)?

    // MARK: State (queue-confined)
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var wantsConnection = false
    private var scanningForAdapter = false
    private var ready = false
    private var failureCount = 0

    private var openWaiter: CheckedContinuation<Result<Void, TransportError>, Never>?

    private var found: [String: CBCharacteristic] = [:]
    private var foundInfo: [CharacteristicInfo] = []
    private var pendingServiceDiscoveries = 0

    private var writeChar: CBCharacteristic?
    private var notifyChar: CBCharacteristic?
    private var awaitingNotifyConfirmation = false
    private var chosen: SerialCandidate?

    private var probeCandidates: [SerialCandidate] = []
    private var probeIndex = 0
    private var probing = false
    private var probeToken = 0
    private var probeBuffer: [UInt8] = []

    private struct PendingWrite {
        var data: Data
        var completion: CheckedContinuation<Result<Void, TransportError>, Never>?
    }
    private var writes: [PendingWrite] = []
    private var writeInFlight = false

    init(adapter: AdapterRecord?, restoresState: Bool = true) {
        let (states, statesContinuation) = AsyncStream<TransportState>.makeStream()
        let (inbound, inboundContinuation) = AsyncStream<[UInt8]>.makeStream()
        self.states = states
        self.statesContinuation = statesContinuation
        self.inbound = inbound
        self.inboundContinuation = inboundContinuation
        self.adapter = adapter
        self.restoresState = restoresState
        super.init()
    }

    // MARK: OBDTransport

    func open() async throws(TransportError) {
        guard adapter != nil else { throw .unavailable(.noAdapterSelected) }
        let result: Result<Void, TransportError> = await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Result<Void, TransportError>, Never>) in
                queue.async { self.beginOpen(cont) }
            }
        } onCancel: {
            queue.async { self.teardown(state: .idle, openResult: .failure(.cancelled)) }
        }
        if case .failure(let e) = result { throw e }
    }

    func close() async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async {
                self.teardown(state: .idle, openResult: .failure(.cancelled))
                cont.resume()
            }
        }
    }

    func send(_ bytes: [UInt8]) async throws(TransportError) {
        let result: Result<Void, TransportError> = await withCheckedContinuation { cont in
            queue.async { self.enqueueWrite(Data(bytes), completion: cont) }
        }
        if case .failure(let e) = result { throw e }
    }

    // MARK: Open / teardown

    private func beginOpen(_ cont: CheckedContinuation<Result<Void, TransportError>, Never>) {
        if ready { cont.resume(returning: .success(())); return }
        openWaiter?.resume(returning: .failure(.cancelled))
        openWaiter = cont
        wantsConnection = true
        failureCount = 0
        emit(.connecting)
        if central == nil {
            let options: [String: Any] = restoresState
                ? [CBCentralManagerOptionRestoreIdentifierKey: Self.restoreIdentifier]
                : [:]
            central = CBCentralManager(delegate: self, queue: queue, options: options)
        } else if central?.state == .poweredOn {
            connectIfNeeded()
        }
    }

    private func teardown(state: TransportState, openResult: Result<Void, TransportError>) {
        wantsConnection = false
        ready = false
        probing = false
        probeToken += 1
        if scanningForAdapter { central?.stopScan(); scanningForAdapter = false }
        if let p = peripheral, let central, p.state != .disconnected { central.cancelPeripheralConnection(p) }
        resetLink()
        openWaiter?.resume(returning: openResult)
        openWaiter = nil
        failWrites(.notConnected)
        emit(state)
    }

    private func resetLink() {
        found = [:]
        foundInfo = []
        pendingServiceDiscoveries = 0
        writeChar = nil
        notifyChar = nil
        awaitingNotifyConfirmation = false
        chosen = nil
        probeCandidates = []
        probeBuffer = []
    }

    private func emit(_ s: TransportState) { statesContinuation.yield(s) }

    private func failOpen(_ error: TransportError) {
        openWaiter?.resume(returning: .failure(error))
        openWaiter = nil
    }

    // MARK: Connection

    private func connectIfNeeded() {
        guard wantsConnection, let central, central.state == .poweredOn, let adapter else { return }
        if peripheral == nil {
            peripheral = central.retrievePeripherals(withIdentifiers: [adapter.peripheralID]).first
        }
        guard let p = peripheral else {
            // Not known to the system (e.g. app reinstalled): scan (foreground) until the remembered adapter shows up.
            if !scanningForAdapter {
                scanningForAdapter = true
                central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
            }
            return
        }
        p.delegate = self
        switch p.state {
        case .connected:
            discover(p)
        case .connecting:
            break
        default:
            // Pending connect: no timeout; iOS completes it whenever the adapter appears (car on).
            central.connect(p, options: nil)
        }
    }

    private func scheduleReconnect() {
        guard wantsConnection else { return }
        failureCount += 1
        let delay = min(pow(2.0, Double(min(failureCount, 5))), 30.0)
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.wantsConnection, !self.ready else { return }
            self.connectIfNeeded()
        }
    }

    private func discover(_ p: CBPeripheral) {
        resetLink()
        p.discoverServices(nil)
    }

    // MARK: Characteristic selection

    private func key(_ c: CBCharacteristic) -> String {
        "\(c.service?.uuid.uuidString ?? "?")/\(c.uuid.uuidString)"
    }

    private func info(_ c: CBCharacteristic) -> CharacteristicInfo {
        var props = Set<CharacteristicInfo.Prop>()
        if c.properties.contains(.read) { props.insert(.read) }
        if c.properties.contains(.write) { props.insert(.write) }
        if c.properties.contains(.writeWithoutResponse) { props.insert(.writeWithoutResponse) }
        if c.properties.contains(.notify) { props.insert(.notify) }
        if c.properties.contains(.indicate) { props.insert(.indicate) }
        return CharacteristicInfo(service: c.service?.uuid.uuidString ?? "?", uuid: c.uuid.uuidString, properties: props)
    }

    private func discoveryFinished() {
        // Cached choice first.
        if let adapter, let s = adapter.serviceUUID, let w = adapter.writeUUID, let n = adapter.notifyUUID,
           let wc = found["\(s)/\(w)"], let nc = found["\(s)/\(n)"] {
            select(write: wc, notify: nc)
            return
        }
        let ranked = SerialCharacteristicSelector.rank(foundInfo)
        guard !ranked.isEmpty else {
            teardownAfterFailure(.noSerialCharacteristic, reason: "No serial characteristic found")
            return
        }
        if ranked.count == 1, let c = candidateChars(ranked[0]) {
            chosen = ranked[0]
            select(write: c.write, notify: c.notify)
        } else {
            probeCandidates = ranked
            probeIndex = 0
            tryNextProbe()
        }
    }

    private func candidateChars(_ c: SerialCandidate) -> (write: CBCharacteristic, notify: CBCharacteristic)? {
        guard let w = found["\(c.write.service)/\(c.write.uuid)"], let n = found["\(c.notify.service)/\(c.notify.uuid)"] else { return nil }
        return (w, n)
    }

    private func select(write: CBCharacteristic, notify: CBCharacteristic) {
        guard let p = peripheral else { return }
        writeChar = write
        notifyChar = notify
        awaitingNotifyConfirmation = true
        p.setNotifyValue(true, for: notify)
    }

    private func tryNextProbe() {
        guard let p = peripheral else { return }
        guard probeIndex < probeCandidates.count else {
            probing = false
            teardownAfterFailure(.noSerialCharacteristic, reason: "No candidate answered ATI")
            return
        }
        let cand = probeCandidates[probeIndex]
        guard let c = candidateChars(cand) else { probeIndex += 1; tryNextProbe(); return }
        chosen = cand
        writeChar = c.write
        notifyChar = c.notify
        probeBuffer = []
        probing = true
        probeToken += 1
        let token = probeToken
        p.setNotifyValue(true, for: c.notify)
        // Give the notify subscription a moment before asking.
        queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.probing, self.probeToken == token else { return }
            self.rawWrite(Data("ATI\r".utf8))
        }
        queue.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, self.probing, self.probeToken == token else { return }
            if let n = self.notifyChar, n.isNotifying, let p = self.peripheral { p.setNotifyValue(false, for: n) }
            self.probeIndex += 1
            self.tryNextProbe()
        }
    }

    private func probeLooksLikeELM() -> Bool {
        let text = String(decoding: probeBuffer, as: UTF8.self).uppercased()
        return text.contains("ELM") || text.contains(">")
    }

    private func finalizeAdapter() {
        guard let p = peripheral, let w = writeChar, let n = notifyChar else { return }
        awaitingNotifyConfirmation = false
        probing = false
        ready = true
        failureCount = 0
        if let central, scanningForAdapter { central.stopScan(); scanningForAdapter = false }
        let name = p.name ?? adapter?.name ?? "Adapter"
        let record = AdapterRecord(peripheralID: p.identifier, name: name,
                                   serviceUUID: w.service?.uuid.uuidString,
                                   writeUUID: w.uuid.uuidString, notifyUUID: n.uuid.uuidString)
        onAdapterResolved?(record)
        emit(.connected(name: name))
        openWaiter?.resume(returning: .success(()))
        openWaiter = nil
        pumpWrites()
    }

    private func teardownAfterFailure(_ error: TransportError, reason: String) {
        if let p = peripheral, let central, p.state != .disconnected { central.cancelPeripheralConnection(p) }
        ready = false
        resetLink()
        failOpen(error == .noSerialCharacteristic ? .openFailed(reason) : error)
        emit(.disconnected(reason: reason))
        // Do not loop forever on an adapter without a serial link; the caller decides whether to retry.
        wantsConnection = false
    }

    // MARK: Writing

    private func rawWrite(_ data: Data) {
        guard let p = peripheral, let w = writeChar else { return }
        let type: CBCharacteristicWriteType = w.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        p.writeValue(data, for: w, type: type)
    }

    private func enqueueWrite(_ data: Data, completion: CheckedContinuation<Result<Void, TransportError>, Never>) {
        guard ready, let p = peripheral, let w = writeChar else {
            completion.resume(returning: .failure(.notConnected))
            return
        }
        let type: CBCharacteristicWriteType = w.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        let size = max(20, p.maximumWriteValueLength(for: type))
        var chunks: [Data] = []
        var i = 0
        while i < data.count {
            chunks.append(data.subdata(in: i ..< min(i + size, data.count)))
            i += size
        }
        if chunks.isEmpty { completion.resume(returning: .success(())); return }
        for (idx, c) in chunks.enumerated() {
            writes.append(PendingWrite(data: c, completion: idx == chunks.count - 1 ? completion : nil))
        }
        pumpWrites()
    }

    private func pumpWrites() {
        guard ready, !writeInFlight, let p = peripheral, let w = writeChar, let next = writes.first else { return }
        if w.properties.contains(.writeWithoutResponse) {
            guard p.canSendWriteWithoutResponse else { return } // resumes via peripheralIsReady
            p.writeValue(next.data, for: w, type: .withoutResponse)
            writes.removeFirst()
            next.completion?.resume(returning: .success(()))
            pumpWrites()
        } else {
            writeInFlight = true
            p.writeValue(next.data, for: w, type: .withResponse)
        }
    }

    private func failWrites(_ error: TransportError) {
        let all = writes
        writes = []
        writeInFlight = false
        for w in all { w.completion?.resume(returning: .failure(error)) }
    }
}

// MARK: - CBCentralManagerDelegate

extension BLETransport: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            connectIfNeeded()
        case .poweredOff:
            ready = false
            failWrites(.notConnected)
            emit(.unavailable(.bluetoothOff))
        case .unauthorized:
            failOpen(.unavailable(.unauthorized))
            emit(.unavailable(.unauthorized))
        case .unsupported:
            failOpen(.unavailable(.unsupported))
            emit(.unavailable(.unsupported))
        default:
            break
        }
    }

    func centralManager(_ central: CBCentralManager, willRestoreState dict: [String: Any]) {
        guard let adapter else { return }
        let restored = dict[CBCentralManagerRestoredStatePeripheralsKey] as? [CBPeripheral] ?? []
        if let p = restored.first(where: { $0.identifier == adapter.peripheralID }) {
            peripheral = p
            p.delegate = self
            wantsConnection = true
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        guard scanningForAdapter, peripheral.identifier == adapter?.peripheralID else { return }
        central.stopScan()
        scanningForAdapter = false
        self.peripheral = peripheral
        connectIfNeeded()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.delegate = self
        discover(peripheral)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        emit(.disconnected(reason: error?.localizedDescription))
        scheduleReconnect()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        let wasReady = ready
        ready = false
        probing = false
        probeToken += 1
        resetLink()
        failWrites(.notConnected)
        guard wantsConnection else { return }
        emit(.disconnected(reason: error?.localizedDescription))
        if wasReady { emit(.connecting) }
        scheduleReconnect()
    }
}

// MARK: - CBPeripheralDelegate

extension BLETransport: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let services = peripheral.services ?? []
        guard error == nil, !services.isEmpty else {
            teardownAfterFailure(.noSerialCharacteristic, reason: error?.localizedDescription ?? "No services")
            return
        }
        pendingServiceDiscoveries = services.count
        for s in services { peripheral.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            found[key(c)] = c
            foundInfo.append(info(c))
        }
        pendingServiceDiscoveries -= 1
        if pendingServiceDiscoveries <= 0 { discoveryFinished() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == notifyChar?.uuid else { return }
        if error != nil {
            if probing { return } // probe timeout moves on
            teardownAfterFailure(.noSerialCharacteristic, reason: error?.localizedDescription ?? "Notify failed")
            return
        }
        if awaitingNotifyConfirmation && characteristic.isNotifying && !probing { finalizeAdapter() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, let data = characteristic.value, characteristic.uuid == notifyChar?.uuid else { return }
        if probing {
            probeBuffer.append(contentsOf: data)
            if probeLooksLikeELM() {
                probing = false
                probeToken += 1
                awaitingNotifyConfirmation = false
                // Let the adapter finish its banner before the session starts talking.
                queue.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.finalizeAdapter() }
            }
            return
        }
        inboundContinuation.yield([UInt8](data))
    }

    func peripheral(_ peripheral: CBPeripheral, didWriteValueFor characteristic: CBCharacteristic, error: Error?) {
        guard writeInFlight, !writes.isEmpty else { return }
        writeInFlight = false
        let done = writes.removeFirst()
        if let error {
            done.completion?.resume(returning: .failure(.writeFailed(error.localizedDescription)))
        } else {
            done.completion?.resume(returning: .success(()))
        }
        pumpWrites()
    }

    func peripheralIsReady(toSendWriteWithoutResponse peripheral: CBPeripheral) {
        pumpWrites()
    }
}
