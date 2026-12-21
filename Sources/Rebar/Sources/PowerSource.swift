import Foundation
import IOKit.ps

/// Battery state from IOKit's power sources API. IOKit posts a run-loop source
/// notification whenever the battery state or percentage changes, so no timer
/// is needed.
@MainActor
final class PowerSource {
    private var runLoopSource: CFRunLoopSource?
    private var onChange: (@MainActor (BatteryInfo?) -> Void)?

    init() {}

    func start(onChange: @escaping @MainActor (BatteryInfo?) -> Void) {
        stop()
        self.onChange = onChange

        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let source = Unmanaged<PowerSource>.fromOpaque(context).takeUnretainedValue()
            MainActor.assumeIsolated {
                source.publish()
            }
        }

        if let unmanaged = IOPSNotificationCreateRunLoopSource(callback, context) {
            let source = unmanaged.takeRetainedValue()
            CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = source
        } else {
            Log.sources.error("IOPSNotificationCreateRunLoopSource returned nil")
        }

        // Publish the current battery immediately.
        publish()
    }

    func stop() {
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
        onChange = nil
    }

    private func publish() {
        onChange?(Self.readBattery())
    }

    // MARK: - Reading IOKit power sources

    /// First internal battery, or `BatteryInfo(isPresent: false)` when the Mac
    /// has no battery. Returns nil only if IOKit fails to provide a snapshot.
    nonisolated static func readBattery() -> BatteryInfo? {
        guard let infoRef = IOPSCopyPowerSourcesInfo() else { return nil }
        let blob = infoRef.takeRetainedValue()
        guard let listRef = IOPSCopyPowerSourcesList(blob) else { return nil }
        let list = listRef.takeRetainedValue() as NSArray

        for element in list {
            let item = element as CFTypeRef
            // IOPSGetPowerSourceDescription follows the Get rule: the returned dictionary is
            // owned by IOKit, not by us. Taking it as retained over-releases and crashes.
            guard let descriptionRef = IOPSGetPowerSourceDescription(blob, item),
                  let description = descriptionRef.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            guard let type = description[kIOPSTypeKey] as? String,
                  type == kIOPSInternalBatteryType else {
                continue
            }
            let current = number(description[kIOPSCurrentCapacityKey])
            let maxCapacity = number(description[kIOPSMaxCapacityKey])
            let charging = bool(description[kIOPSIsChargingKey])
            let state = description[kIOPSPowerSourceStateKey] as? String
            let onAC = charging || state == kIOPSACPowerValue
            guard maxCapacity > 0 else {
                return BatteryInfo(percent: 0, isPresent: true, isCharging: charging, isOnAC: onAC)
            }
            let percent = min(100, max(0, current / maxCapacity * 100))
            return BatteryInfo(percent: percent, isPresent: true, isCharging: charging, isOnAC: onAC)
        }

        // No internal battery (desktop Mac): wall power.
        return BatteryInfo(percent: 0, isPresent: false, isCharging: false, isOnAC: true)
    }

    private nonisolated static func number(_ value: Any?) -> Double {
        if let number = value as? NSNumber {
            return number.doubleValue
        }
        if let value = value as? Double {
            return value
        }
        if let value = value as? Int {
            return Double(value)
        }
        return 0
    }

    private nonisolated static func bool(_ value: Any?) -> Bool {
        if let number = value as? NSNumber {
            return number.boolValue
        }
        if let value = value as? Bool {
            return value
        }
        return false
    }
}
