import Foundation

/// Tracks now-playing metadata from Spotify and Apple Music via
/// `DistributedNotificationCenter`. Both apps post their state in the
/// notification's `userInfo`, so no scripting or process spawn is needed.
@MainActor
final class MediaSource {
    private let enabled: Set<String>
    private var spotifyToken: NSObjectProtocol?
    private var musicToken: NSObjectProtocol?
    private var spotifyInfo: NowPlayingInfo?
    private var musicInfo: NowPlayingInfo?
    private var onChange: (@MainActor (NowPlayingInfo?) -> Void)?

    /// `sources` is the configured list (`"spotify"`, `"music"`).
    init(sources: [String]) {
        enabled = Set(sources.map { $0.lowercased() })
    }

    func start(onChange: @escaping @MainActor (NowPlayingInfo?) -> Void) {
        stop()
        self.onChange = onChange
        spotifyInfo = nil
        musicInfo = nil

        let center = DistributedNotificationCenter.default()
        let queue = OperationQueue.main

        if enabled.contains("spotify") {
            spotifyToken = center.addObserver(
                forName: Notification.Name("com.spotify.client.PlaybackStateChanged"),
                object: nil,
                queue: queue
            ) { [weak self] notification in
                // Parse off-actor: only a Sendable NowPlayingInfo? crosses to the main actor.
                let info = MediaSource.parseSpotify(MediaSource.stringUserInfo(notification.userInfo))
                MainActor.assumeIsolated {
                    self?.applySpotify(info)
                }
            }
        }

        if enabled.contains("music") {
            musicToken = center.addObserver(
                forName: Notification.Name("com.apple.Music.playerInfo"),
                object: nil,
                queue: queue
            ) { [weak self] notification in
                let info = MediaSource.parseMusic(MediaSource.stringUserInfo(notification.userInfo))
                MainActor.assumeIsolated {
                    self?.applyMusic(info)
                }
            }
        }

        emit()
    }

    func stop() {
        let center = DistributedNotificationCenter.default()
        if let spotifyToken {
            center.removeObserver(spotifyToken)
        }
        if let musicToken {
            center.removeObserver(musicToken)
        }
        spotifyToken = nil
        musicToken = nil
        spotifyInfo = nil
        musicInfo = nil
        onChange = nil
    }

    // MARK: - Event handling

    private func applySpotify(_ info: NowPlayingInfo?) {
        guard onChange != nil else { return }
        spotifyInfo = info
        emit()
    }

    private func applyMusic(_ info: NowPlayingInfo?) {
        guard onChange != nil else { return }
        musicInfo = info
        emit()
    }

    /// A playing enabled source wins (Spotify before Music), then a paused
    /// enabled source, otherwise nothing.
    private func emit() {
        onChange?(currentSelection())
    }

    private func currentSelection() -> NowPlayingInfo? {
        let spotify = enabled.contains("spotify") ? spotifyInfo : nil
        let music = enabled.contains("music") ? musicInfo : nil

        if let spotify, spotify.isPlaying { return spotify }
        if let music, music.isPlaying { return music }
        if let spotify, !spotify.isPlaying { return spotify }
        if let music, !music.isPlaying { return music }
        return nil
    }

    // MARK: - Pure parsing (called from tests and notification observers)

    /// Parses the `userInfo` of `com.spotify.client.PlaybackStateChanged`.
    nonisolated static func parseSpotify(_ userInfo: [String: Any]) -> NowPlayingInfo? {
        parse(
            userInfo,
            statusKey: "PlaybackStatus",
            source: "spotify"
        )
    }

    /// Parses the `userInfo` of `com.apple.Music.playerInfo`.
    nonisolated static func parseMusic(_ userInfo: [String: Any]) -> NowPlayingInfo? {
        parse(
            userInfo,
            statusKey: "Player State",
            source: "music"
        )
    }

    private nonisolated static func parse(
        _ userInfo: [String: Any],
        statusKey: String,
        source: String
    ) -> NowPlayingInfo? {
        guard let status = nonEmptyString(userInfo[statusKey])?.lowercased() else { return nil }
        let isPlaying: Bool
        switch status {
        case "playing":
            isPlaying = true
        case "paused":
            isPlaying = false
        default:
            // "stopped" and unknown states mean there is nothing to display.
            return nil
        }

        let title = nonEmptyString(userInfo["Name"])
        let artist = nonEmptyString(userInfo["Artist"])
        guard title != nil || artist != nil else { return nil }

        return NowPlayingInfo(
            source: source,
            artist: artist,
            title: title,
            isPlaying: isPlaying
        )
    }

    /// Accepts String, NSString and NSNumber payloads defensively.
    private nonisolated static func stringValue(_ value: Any?) -> String? {
        switch value {
        case let number as NSNumber:
            return number.stringValue
        case let string as String:
            return string
        case let string as NSString:
            return string as String
        default:
            return nil
        }
    }

    private nonisolated static func nonEmptyString(_ value: Any?) -> String? {
        guard let text = stringValue(value)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return nil
        }
        return text
    }

    /// Copies the notification's `[AnyHashable: Any]` payload into a `[String: Any]`.
    private nonisolated static func stringUserInfo(_ userInfo: [AnyHashable: Any]?) -> [String: Any] {
        guard let userInfo else { return [:] }
        var result: [String: Any] = [:]
        for (key, value) in userInfo {
            if let key = key as? String {
                result[key] = value
            } else if let key = key as? NSString {
                result[key as String] = value
            }
        }
        return result
    }
}
