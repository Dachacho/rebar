import Foundation
import Testing
@testable import Rebar

@Suite struct SourceTests {
    // MARK: - Spotify parsing

    @Test func spotifyPlaying() {
        let info = MediaSource.parseSpotify([
            "Name": "Midnight City",
            "Artist": "M83",
            "Album": "Hurry Up, We're Dreaming",
            "PlaybackStatus": "Playing",
        ])
        #expect(info == NowPlayingInfo(
            source: "spotify",
            artist: "M83",
            title: "Midnight City",
            isPlaying: true
        ))
    }

    @Test func spotifyPaused() {
        let info = MediaSource.parseSpotify([
            "Name": "Midnight City",
            "Artist": "M83",
            "PlaybackStatus": "Paused",
        ])
        #expect(info == NowPlayingInfo(
            source: "spotify",
            artist: "M83",
            title: "Midnight City",
            isPlaying: false
        ))
    }

    @Test func spotifyStopped() {
        #expect(MediaSource.parseSpotify([
            "Name": "Midnight City",
            "Artist": "M83",
            "PlaybackStatus": "Stopped",
        ]) == nil)
        #expect(MediaSource.parseSpotify(["PlaybackStatus": "Stopped"]) == nil)
    }

    @Test func spotifyMissingFields() {
        // Artist missing, title present.
        #expect(MediaSource.parseSpotify([
            "Name": "Solo Track",
            "PlaybackStatus": "Playing",
        ]) == NowPlayingInfo(source: "spotify", artist: nil, title: "Solo Track", isPlaying: true))

        // Title missing, artist present.
        #expect(MediaSource.parseSpotify([
            "Artist": "Band",
            "PlaybackStatus": "Paused",
        ]) == NowPlayingInfo(source: "spotify", artist: "Band", title: nil, isPlaying: false))

        // Status missing -> not displayable.
        #expect(MediaSource.parseSpotify(["Name": "Song", "Artist": "Band"]) == nil)

        // No title and no artist -> nothing to show.
        #expect(MediaSource.parseSpotify(["PlaybackStatus": "Playing"]) == nil)

        // Empty payload.
        #expect(MediaSource.parseSpotify([:]) == nil)

        // Blank strings count as missing.
        #expect(MediaSource.parseSpotify([
            "Name": "   ",
            "Artist": "",
            "PlaybackStatus": "Playing",
        ]) == nil)
    }

    @Test func spotifyDefensiveValueTypes() {
        let info = MediaSource.parseSpotify([
            "Name": NSString(string: "Song"),
            "Artist": NSNumber(value: 42),
            "PlaybackStatus": NSString(string: "Playing"),
        ])
        #expect(info == NowPlayingInfo(source: "spotify", artist: "42", title: "Song", isPlaying: true))
    }

    // MARK: - Music parsing

    @Test func musicPlaying() {
        let info = MediaSource.parseMusic([
            "Name": "Dreams",
            "Artist": "Fleetwood Mac",
            "Album": "Rumours",
            "Player State": "Playing",
        ])
        #expect(info == NowPlayingInfo(
            source: "music",
            artist: "Fleetwood Mac",
            title: "Dreams",
            isPlaying: true
        ))
    }

    @Test func musicPaused() {
        let info = MediaSource.parseMusic([
            "Name": "Dreams",
            "Artist": "Fleetwood Mac",
            "Player State": "Paused",
        ])
        #expect(info == NowPlayingInfo(
            source: "music",
            artist: "Fleetwood Mac",
            title: "Dreams",
            isPlaying: false
        ))
    }

    @Test func musicStopped() {
        #expect(MediaSource.parseMusic([
            "Name": "Dreams",
            "Artist": "Fleetwood Mac",
            "Player State": "Stopped",
        ]) == nil)
        #expect(MediaSource.parseMusic(["Player State": "Stopped"]) == nil)
    }

    @Test func musicMissingFields() {
        // Artist missing, title present.
        #expect(MediaSource.parseMusic([
            "Name": "Solo Track",
            "Player State": "Playing",
        ]) == NowPlayingInfo(source: "music", artist: nil, title: "Solo Track", isPlaying: true))

        // Title missing, artist present.
        #expect(MediaSource.parseMusic([
            "Artist": "Band",
            "Player State": "Paused",
        ]) == NowPlayingInfo(source: "music", artist: "Band", title: nil, isPlaying: false))

        // State missing -> nil.
        #expect(MediaSource.parseMusic(["Name": "Song", "Artist": "Band"]) == nil)

        // No metadata -> nil.
        #expect(MediaSource.parseMusic(["Player State": "Playing"]) == nil)

        // Empty payload.
        #expect(MediaSource.parseMusic([:]) == nil)

        // Wrong key ("PlaybackStatus" is Spotify's) -> nil.
        #expect(MediaSource.parseMusic([
            "Name": "Song",
            "PlaybackStatus": "Playing",
        ]) == nil)
    }

    @Test func musicDefensiveValueTypes() {
        let info = MediaSource.parseMusic([
            "Name": NSString(string: "Song"),
            "Artist": NSNumber(value: 7),
            "Player State": "Paused",
        ])
        #expect(info == NowPlayingInfo(source: "music", artist: "7", title: "Song", isPlaying: false))
    }

    @Test func mediaStatusIsCaseInsensitive() {
        #expect(MediaSource.parseSpotify([
            "Name": "Song",
            "PlaybackStatus": "playing",
        ])?.isPlaying == true)
        #expect(MediaSource.parseMusic([
            "Name": "Song",
            "Player State": "PAUSED",
        ])?.isPlaying == false)
    }

    // MARK: - System

    @Test @MainActor func systemSampleFirstCallHasNoCPUAndRAMInRange() throws {
        let source = SystemSource()
        let first = source.sample()
        #expect(first.cpuPercent == nil)
        let firstRAM = try #require(first.ramPercent)
        #expect(firstRAM >= 0 && firstRAM <= 100)

        let second = source.sample()
        let secondRAM = try #require(second.ramPercent)
        #expect(secondRAM >= 0 && secondRAM <= 100)
        if let cpu = second.cpuPercent {
            #expect(cpu >= 0 && cpu <= 100)
        }
    }

    @Test @MainActor func systemSampleCPUAfterDelayIsInRange() async throws {
        let source = SystemSource()
        _ = source.sample()
        try await Task.sleep(for: .milliseconds(100))
        let sample = source.sample()
        let ram = try #require(sample.ramPercent)
        #expect(ram >= 0 && ram <= 100)
        if let cpu = sample.cpuPercent {
            #expect(cpu >= 0 && cpu <= 100)
        }
    }

    // MARK: - Battery

    @Test func batteryReadingIsInRange() {
        guard let battery = PowerSource.readBattery() else { return }
        if battery.isPresent {
            #expect(battery.percent >= 0 && battery.percent <= 100)
        } else {
            #expect(battery.percent == 0)
            #expect(battery.isCharging == false)
        }
    }

    // MARK: - Wi-Fi RSSI sanitization

    @Test func rssiSanitization() {
        #expect(NetSource.sanitizeRSSI(nil) == nil)
        #expect(NetSource.sanitizeRSSI(0) == nil)
        #expect(NetSource.sanitizeRSSI(-1) == nil)
        #expect(NetSource.sanitizeRSSI(-60) == -60)
        #expect(NetSource.sanitizeRSSI(-30) == -30)
    }
}
