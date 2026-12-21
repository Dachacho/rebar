import Foundation
import IOKit
import IOKit.ps

/// Battery popup detail from IOKit power sources and the `AppleSmartBattery` registry
/// node. Read-only, in-process, no process spawns (SPEC §14.5).
enum BatteryDetailSource {
    /// IOKit.ps returns these sentinel values for `IOPSGetTimeRemainingEstimate`.
    private static let timeUnknown: CFTimeInterval = -1.0
    private static let timeUnlimited: CFTimeInterval = -2.0

    nonisolated static func read(lowThreshold: Double, criticalThreshold: Double) -> BatteryDetail? {
        guard let infoRef = IOPSCopyPowerSourcesInfo() else { return nil }
        let blob = infoRef.takeRetainedValue()
        guard let listRef = IOPSCopyPowerSourcesList(blob) else { return nil }
        let list = listRef.takeRetainedValue() as NSArray

        for element in list {
            let item = element as CFTypeRef
            // `IOPSGetPowerSourceDescription` follows the Get rule (same as PowerSource.swift).
            guard let descriptionRef = IOPSGetPowerSourceDescription(blob, item),
                  let description = descriptionRef.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            guard let type = description[kIOPSTypeKey] as? String,
                  type == kIOPSInternalBatteryType else { continue }

            let current = number(description[kIOPSCurrentCapacityKey])
            let maxCapacity = number(description[kIOPSMaxCapacityKey])
            let charging = boolean(description[kIOPSIsChargingKey])
            let percent = maxCapacity > 0 ? min(100, max(0, current / maxCapacity * 100)) : 0
            let powerState = description[kIOPSPowerSourceStateKey] as? String
            let onAC = powerState == kIOPSACPowerValue || powerState == "AC Power"

            let state: BatteryState
            if charging {
                state = .charging
            } else if onAC {
                state = .full
            } else {
                state = .onBattery
            }

            let health = readSmartBattery()
            let condition = nonEmpty(health.condition)
                ?? nonEmpty(description[kIOPSBatteryHealthConditionKey] as? String)
                ?? nonEmpty(description[kIOPSBatteryHealthKey] as? String)
            return BatteryDetail(
                percent: percent,
                state: state,
                timeRemaining: timeRemaining(state: state, description: description),
                powerSource: onAC ? "AC Power" : "Battery",
                cycleCount: health.cycleCount,
                condition: condition,
                lowThreshold: lowThreshold,
                criticalThreshold: criticalThreshold
            )
        }
        return nil
    }

    // MARK: - Time remaining

    private nonisolated static func timeRemaining(state: BatteryState, description: [String: Any]) -> String? {
        let estimate = IOPSGetTimeRemainingEstimate()
        if estimate >= 0, estimate.isFinite {
            return formatDuration(seconds: Int(estimate.rounded()))
        }
        if estimate == timeUnlimited { return nil }
        if estimate != timeUnknown {
            // Any other negative sentinel is unknown too; fall through to the dict.
        }
        switch state {
        case .full:
            return nil
        case .charging:
            if let minutes = intValue(description[kIOPSTimeToFullChargeKey]), minutes >= 0 {
                return PopupDocuments.formatMinutes(minutes) ?? "—"
            }
        case .onBattery:
            if let minutes = intValue(description[kIOPSTimeToEmptyKey]), minutes >= 0 {
                return PopupDocuments.formatMinutes(minutes) ?? "—"
            }
        }
        return "Calculating…"
    }

    nonisolated static func formatDuration(seconds: Int) -> String {
        let minutes = max(0, Int((Double(seconds) / 60).rounded()))
        return PopupDocuments.formatMinutes(minutes) ?? "—"
    }

    // MARK: - AppleSmartBattery registry node

    nonisolated static func readSmartBattery() -> (cycleCount: Int?, condition: String?) {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return (nil, nil) }
        defer { IOObjectRelease(service) }
        let cycle = property(service, "CycleCount") as? NSNumber
        let condition = stringProperty(service, "Condition") ?? stringProperty(service, "BatteryHealth")
        return (cycle?.intValue, condition)
    }

    private nonisolated static func property(_ entry: io_registry_entry_t, _ name: String) -> Any? {
        guard let unmanaged = IORegistryEntryCreateCFProperty(entry, name as CFString, kCFAllocatorDefault, 0) else {
            return nil
        }
        return unmanaged.takeRetainedValue()
    }

    private nonisolated static func stringProperty(_ entry: io_registry_entry_t, _ name: String) -> String? {
        guard let value = property(entry, name) else { return nil }
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return nil
    }

    // MARK: - IOPS dictionary helpers

    private nonisolated static func nonEmpty(_ text: String?) -> String? {
        guard let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed
    }

    private nonisolated static func number(_ value: Any?) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let value = value as? Double { return value }
        if let value = value as? Int { return Double(value) }
        return 0
    }

    private nonisolated static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let value = value as? Int { return value }
        return nil
    }

    private nonisolated static func boolean(_ value: Any?) -> Bool {
        if let number = value as? NSNumber { return number.boolValue }
        if let value = value as? Bool { return value }
        return false
    }
}
