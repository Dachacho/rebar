import Foundation

/// Reads the active Focus mode from macOS's private Do Not Disturb database.
///
/// Verified on macOS 15.8.4:
/// - `DNDStateService` (`DoNotDisturb.framework`) is rejected by `donotdisturbd` with
///   "XPC connection without any valid entitlements tried to connect, will reject".
/// - `~/Library/DoNotDisturb/DB` is TCC-protected; reading it needs Full Disk Access.
/// Files: `Assertions.json` (`data[].storeAssertionRecords[].assertionDetails.assertionDetailsModeIdentifier`)
/// and `ModeConfigurations.json` (`data[].modeConfigurations.<id>.mode` name/symbolImageName).
/// Unreadable, missing or malformed input fails safe to "no Focus".
enum FocusReader {
    static let defaultSymbol = "moon.fill"

    static func read(
        assertionsURL: URL = RebarPaths.focusAssertionsURL,
        modeConfigurationsURL: URL = RebarPaths.focusModeConfigurationsURL
    ) -> FocusInfo? {
        guard let assertions = try? Data(contentsOf: assertionsURL) else { return nil }
        let modes = try? Data(contentsOf: modeConfigurationsURL)
        return parse(assertionsData: assertions, modeConfigurationsData: modes)
    }

    static func parse(assertionsData: Data, modeConfigurationsData: Data?) -> FocusInfo? {
        guard let object = try? JSONSerialization.jsonObject(with: assertionsData),
              let root = object as? [String: Any],
              let stores = root["data"] as? [[String: Any]] else { return nil }

        var activeMode: String?
        var activeTimestamp = -Double.infinity
        for store in stores {
            let records = store["storeAssertionRecords"] as? [[String: Any]] ?? []
            for record in records {
                let details = record["assertionDetails"] as? [String: Any] ?? record
                let raw = details["assertionDetailsModeIdentifier"] as? String
                    ?? record["assertionDetailsModeIdentifier"] as? String
                guard let modeID = raw, !modeID.isEmpty else { continue }
                let timestamp = (record["assertionStartDateTimestamp"] as? NSNumber)?.doubleValue ?? 0
                if activeMode == nil || timestamp > activeTimestamp {
                    activeMode = modeID
                    activeTimestamp = timestamp
                }
            }
        }
        guard let modeID = activeMode else { return nil }

        let metadata = modeMetadata(for: modeID, data: modeConfigurationsData)
        return FocusInfo(modeIdentifier: modeID, name: metadata.name, symbol: metadata.symbol)
    }

    private static func modeMetadata(for modeID: String, data: Data?) -> (name: String?, symbol: String?) {
        guard let data,
              let object = try? JSONSerialization.jsonObject(with: data),
              let root = object as? [String: Any],
              let stores = root["data"] as? [[String: Any]] else { return (nil, nil) }
        for store in stores {
            guard let configurations = store["modeConfigurations"] as? [String: Any] else { continue }
            if let entry = configurations[modeID] as? [String: Any],
               let mode = entry["mode"] as? [String: Any] {
                return fields(from: mode)
            }
            for value in configurations.values {
                guard let entry = value as? [String: Any],
                      let mode = entry["mode"] as? [String: Any],
                      (mode["modeIdentifier"] as? String) == modeID else { continue }
                return fields(from: mode)
            }
        }
        return (nil, nil)
    }

    private static func fields(from mode: [String: Any]) -> (name: String?, symbol: String?) {
        let name = (mode["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let symbol = (mode["symbolImageName"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        return (
            name?.isEmpty == true ? nil : name,
            symbol?.isEmpty == true ? nil : symbol
        )
    }
}
