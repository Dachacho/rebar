import CoreWLAN
import Foundation
import Network

/// Network reachability from `NWPathMonitor` plus Wi-Fi RSSI from CoreWLAN.
/// Path changes arrive on a utility queue and are hopped to the main actor;
/// `refreshRSSI()` is driven by the shared ticker.
@MainActor
final class NetSource {
    private let queue = DispatchQueue(label: "com.rebar.net.path", qos: .utility)
    private var monitor: NWPathMonitor?
    private var onChange: (@MainActor (NetworkInfo) -> Void)?
    private var isConnected = false
    private var rssi: Int?
    private var generation = 0

    init() {}

    func start(onChange: @escaping @MainActor (NetworkInfo) -> Void) {
        stop()
        self.onChange = onChange
        isConnected = false
        rssi = nil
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

        // Publish an initial state right away; the first path update follows.
        refreshRSSI()
    }

    func stop() {
        generation &+= 1
        monitor?.cancel()
        monitor = nil
        onChange = nil
    }

    /// Reads the Wi-Fi RSSI on the main actor and publishes the current state.
    func refreshRSSI() {
        let reading = CWWiFiClient.shared().interface()?.rssiValue()
        rssi = Self.sanitizeRSSI(reading)
        emit()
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
            refreshRSSI()
        } else {
            rssi = nil
            emit()
        }
    }

    private func emit() {
        onChange?(NetworkInfo(isConnected: isConnected, rssi: rssi))
    }
}
