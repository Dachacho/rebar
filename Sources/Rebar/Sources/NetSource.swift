import CoreWLAN
import Foundation
import Network

/// Network reachability from `NWPathMonitor` plus Wi-Fi RSSI from CoreWLAN.
/// Both path updates and CoreWLAN RSSI reads run on a utility queue and hop to the
/// main actor so `airportd` IPC never blocks UI rendering.
@MainActor
final class NetSource {
    private let queue = DispatchQueue(label: "com.rebar.net.path", qos: .utility)
    private var monitor: NWPathMonitor?
    private var onChange: (@MainActor (NetworkInfo) -> Void)?
    private var isConnected = false
    private var rssi: Int?
    private var lastPublished: NetworkInfo?
    private var generation = 0
    private var rssiInFlight = false

    init() {}

    func start(onChange: @escaping @MainActor (NetworkInfo) -> Void) {
        stop()
        self.onChange = onChange
        isConnected = false
        rssi = nil
        lastPublished = nil
        rssiInFlight = false
        generation &+= 1
        let currentGeneration = generation

        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] path in
            // Extract a Sendable value before hopping to the main actor.
            let connected = path.status == .satisfied
            Task { @MainActor [weak self] in
                self?.handlePath(isConnected: connected, generation: currentGeneration)
            }
        }
        monitor.start(queue: queue)
        self.monitor = monitor

        // Publish an initial state right away; the first path update and RSSI read follow.
        emit()
        refreshRSSI()
    }

    func stop() {
        generation &+= 1
        rssiInFlight = false
        monitor?.cancel()
        monitor = nil
        onChange = nil
        lastPublished = nil
    }

    /// Reads Wi-Fi RSSI off the main actor and publishes only when `NetworkInfo` changes.
    func refreshRSSI() {
        guard !rssiInFlight else { return }
        rssiInFlight = true
        let currentGeneration = generation
        queue.async { [weak self] in
            let reading = CWWiFiClient.shared().interface()?.rssiValue()
            let sanitized = Self.sanitizeRSSI(reading)
            Task { @MainActor [weak self] in
                guard let self, self.generation == currentGeneration else { return }
                self.rssiInFlight = false
                self.rssi = sanitized
                self.emit()
            }
        }
    }

    /// CoreWLAN returns 0 on error or when not associated; some systems report
    /// -1 for "no reading". Both mean no value. Valid RSSI is negative dBm.
    nonisolated static func sanitizeRSSI(_ value: Int?) -> Int? {
        guard let value, value != 0, value != -1 else { return nil }
        return value
    }

    private func handlePath(isConnected connected: Bool, generation: Int) {
        guard monitor != nil, generation == self.generation else { return }
        isConnected = connected
        if connected {
            emit()
            refreshRSSI()
        } else {
            rssi = nil
            emit()
        }
    }

    private func emit() {
        let info = NetworkInfo(isConnected: isConnected, rssi: rssi)
        guard info != lastPublished else { return }
        lastPublished = info
        onChange?(info)
    }
}
