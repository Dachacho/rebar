import Foundation

/// Tracks spaceman's `status.last_error` for the workspace error dot (SPEC §14.2).
///
/// The error appears when spaceman reports it, clears when spaceman clears it, and
/// also expires after 30 s. An expired message stays hidden while spaceman keeps
/// reporting the same text; a new error text (or a clear followed by a new error)
/// shows again.
struct SpacemanErrorTracker: Sendable {
    static let displayDuration: TimeInterval = 30

    private(set) var message: String?
    private var expiresAt: Date?
    private var lastRaw: String?
    private var expiredRaw: String?

    /// Feeds a raw `last_error`; returns true when the visible message changed.
    mutating func update(raw: String?, now: Date) -> Bool {
        let normalized: String? = raw.flatMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        lastRaw = normalized
        guard let normalized else {
            let changed = message != nil || expiredRaw != nil || expiresAt != nil
            message = nil
            expiresAt = nil
            expiredRaw = nil
            return changed
        }
        if normalized == expiredRaw {
            guard message != nil else { return false }
            message = nil
            expiresAt = nil
            return true
        }
        guard message != normalized else { return false }
        expiredRaw = nil
        message = normalized
        expiresAt = now.addingTimeInterval(Self.displayDuration)
        return true
    }

    mutating func expireIfDue(now: Date) -> Bool {
        guard message != nil, let expiresAt, now >= expiresAt else { return false }
        expiredRaw = lastRaw
        message = nil
        self.expiresAt = nil
        return true
    }

    var nextDeadline: Date? {
        message == nil ? nil : expiresAt
    }
}

/// One-shot bar error badge for spaceman `gaps.top < bar.height` (SPEC §14.2 settings sync).
/// Shows once per (gap, bar-height) pair for 30 s; re-arms only after the condition clears.
struct GapWarningTracker: Sendable {
    static let displayDuration: TimeInterval = 30

    private(set) var text: String?
    private var expiresAt: Date?
    private var lastShownKey: String?

    mutating func update(
        gaps: SpacemanGaps?,
        barHeight: Double,
        spacemanAvailable: Bool,
        now: Date
    ) -> Bool {
        guard spacemanAvailable else {
            let changed = text != nil
            text = nil
            expiresAt = nil
            return changed
        }
        guard let gaps else {
            let changed = text != nil
            text = nil
            expiresAt = nil
            return changed
        }
        guard let warning = SpacemanGapsReader.warning(gaps: gaps, barHeight: barHeight) else {
            lastShownKey = nil
            let changed = text != nil
            text = nil
            expiresAt = nil
            return changed
        }
        if lastShownKey == warning.key { return false }
        lastShownKey = warning.key
        text = warning.text
        expiresAt = now.addingTimeInterval(Self.displayDuration)
        return true
    }

    mutating func expireIfDue(now: Date) -> Bool {
        guard text != nil, let expiresAt, now >= expiresAt else { return false }
        text = nil
        self.expiresAt = nil
        return true
    }

    var nextDeadline: Date? {
        text == nil ? nil : expiresAt
    }
}

/// Owns the transient bar badges for spaceman state (error dot + gaps warning).
@MainActor
final class SpacemanBadges {
    private var errors = SpacemanErrorTracker()
    private var gapWarning = GapWarningTracker()
    private(set) var gaps: SpacemanGaps?

    var errorMessage: String? { errors.message }
    var gapWarningText: String? { gapWarning.text }

    var nextDeadline: Date? {
        switch (errors.nextDeadline, gapWarning.nextDeadline) {
        case let (left?, right?): return min(left, right)
        case let (left?, nil): return left
        case let (nil, right?): return right
        default: return nil
        }
    }

    func updateError(raw: String?, now: Date) -> Bool {
        errors.update(raw: raw, now: now)
    }

    func updateGaps(
        _ gaps: SpacemanGaps?,
        barHeight: Double,
        spacemanAvailable: Bool,
        now: Date
    ) -> Bool {
        self.gaps = gaps
        return gapWarning.update(
            gaps: gaps,
            barHeight: barHeight,
            spacemanAvailable: spacemanAvailable,
            now: now
        )
    }

    func expireIfDue(now: Date) -> Bool {
        let errorChanged = errors.expireIfDue(now: now)
        let gapChanged = gapWarning.expireIfDue(now: now)
        return errorChanged || gapChanged
    }
}
