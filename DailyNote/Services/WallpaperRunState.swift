import Foundation

/// Bookkeeping for the refresh shortcut, modelled on Ink (docs/Ink-lockscreen-reverse.md §12):
/// - "Get Wallpaper Mode" only *requests* Home Screen changes; "Confirm Wallpaper Applied" commits them,
///   so a run that dies half-way (e.g. the user denies Set Wallpaper) is redone next time;
/// - a run whose shortcut never asked for the mode is an old copy of the shortcut ("legacy");
/// - a run within 15 minutes of the app (or a control) starting the shortcut is user-triggered,
///   anything else came from an automation;
/// - a wallpaper generated but never confirmed means iOS created it without applying it.
enum WallpaperRunState {
    private static var d: UserDefaults { .shared }
    private typealias Key = AppConstants.Key

    /// Runs started by the app count as user-triggered for this long.
    static let appTriggerWindow: TimeInterval = 15 * 60
    /// The Home Screen image is not set again while unchanged for this long.
    static let homeReuseWindow: TimeInterval = 24 * 3600
    /// A generated wallpaper that wasn't confirmed within this delay was probably not applied.
    static let applyGrace: TimeInterval = 120

    private static func date(_ key: String) -> Date? {
        let t = d.double(forKey: key)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    private static func stamp(_ key: String, _ date: Date = Date()) {
        d.set(date.timeIntervalSince1970, forKey: key)
    }

    // MARK: Reads

    static var lastApplied: Date? { d.object(forKey: Key.wallpaperAppliedAt) as? Date }
    static var lastGenerated: Date? { date(Key.wallpaperGeneratedAt) }
    static var lastLegacyRun: Date? { date(Key.wallpaperLegacyRunAt) }
    static var lastUnattendedRun: Date? { date(Key.wallpaperUnattendedRunAt) }
    static var generatedDigest: String? { d.string(forKey: Key.wallpaperGeneratedDigest) }
    static var appliedDigest: String? { d.string(forKey: Key.wallpaperAppliedDigest) }
    static var isPhotoMissing: Bool { d.bool(forKey: Key.wallpaperPhotoMissing) }
    /// Token returned by the last "Get Wallpaper Mode", for the troubleshooting screen.
    static var lastMode: String? { d.string(forKey: Key.wallpaperLastMode) }

    /// The shortcut generated an image after the last confirmation and never confirmed it.
    static var isGeneratedButNotApplied: Bool {
        guard let generated = lastGenerated else { return false }
        guard Date().timeIntervalSince(generated) > applyGrace else { return false }
        guard let applied = lastApplied else { return true }
        return generated.timeIntervalSince(applied) > applyGrace
    }

    /// The installed shortcut predates "Get Wallpaper Mode" (it never asked for the mode on its last run).
    static var isLegacyShortcut: Bool {
        guard let legacy = lastLegacyRun else { return false }
        guard let generated = lastGenerated else { return true }
        return abs(generated.timeIntervalSince(legacy)) < 5
    }

    /// An automation (not the user) ran the shortcut in the last two days.
    static var isAutomationDetected: Bool {
        guard let run = lastUnattendedRun else { return false }
        return Date().timeIntervalSince(run) < 48 * 3600
    }

    // MARK: Get Wallpaper Mode

    static func markModeRequested() {
        stamp(Key.wallpaperModeRequestedAt)
    }

    /// Records the token the shortcut received.
    static func recordMode(_ token: String) {
        d.set(token, forKey: Key.wallpaperLastMode)
    }

    /// Whether the Home Screen still shows `signature`, applied less than a day ago.
    static func isHomeCurrent(_ signature: String) -> Bool {
        guard d.string(forKey: Key.wallpaperHomeApplied) == signature,
              let at = date(Key.wallpaperHomeAppliedAt) else { return false }
        let age = Date().timeIntervalSince(at)
        return age >= 0 && age < homeReuseWindow
    }

    /// The Home Screen image this run is about to set (`nil`: this run leaves the Home Screen alone).
    static func requestHome(_ signature: String?) {
        if let signature {
            d.set(signature, forKey: Key.wallpaperHomeRequested)
        } else {
            d.removeObject(forKey: Key.wallpaperHomeRequested)
        }
    }

    static func setPhotoMissing(_ missing: Bool) {
        d.set(missing, forKey: Key.wallpaperPhotoMissing)
    }

    // MARK: Generate Latest Wallpaper

    enum Origin: String { case current, legacy }
    enum Trigger: String { case app, automation }

    /// Called by "Generate Latest Wallpaper". Returns who ran it and which shortcut version.
    @discardableResult
    static func markGenerated(digest: String) -> (origin: Origin, trigger: Trigger) {
        let now = Date()
        stamp(Key.wallpaperGeneratedAt, now)
        d.set(digest, forKey: Key.wallpaperGeneratedDigest)

        // A fresh, unconsumed mode request means the current shortcut asked for the mode first.
        let requested = d.double(forKey: Key.wallpaperModeRequestedAt)
        let consumed = d.double(forKey: Key.wallpaperModeConsumedAt)
        let origin: Origin
        if requested > consumed, now.timeIntervalSince1970 - requested < 10 * 60 {
            d.set(requested, forKey: Key.wallpaperModeConsumedAt)
            d.removeObject(forKey: Key.wallpaperLegacyRunAt)
            origin = .current
        } else {
            stamp(Key.wallpaperLegacyRunAt, now)
            origin = .legacy
        }

        let appTriggered = d.double(forKey: Key.wallpaperAppTriggeredAt)
        let trigger: Trigger
        if appTriggered > 0, now.timeIntervalSince1970 - appTriggered <= appTriggerWindow {
            trigger = .app
        } else {
            stamp(Key.wallpaperUnattendedRunAt, now)
            trigger = .automation
        }
        return (origin, trigger)
    }

    // MARK: Confirm Wallpaper Applied

    /// Commits what this run requested: the applied time, the content digest and the Home Screen image.
    static func markApplied() {
        let now = Date()
        d.set(now, forKey: Key.wallpaperAppliedAt)
        d.set(d.integer(forKey: Key.wallpaperAppliedCount) + 1, forKey: Key.wallpaperAppliedCount)
        if let digest = generatedDigest { d.set(digest, forKey: Key.wallpaperAppliedDigest) }
        if let home = d.string(forKey: Key.wallpaperHomeRequested) {
            d.set(home, forKey: Key.wallpaperHomeApplied)
            stamp(Key.wallpaperHomeAppliedAt, now)
            d.removeObject(forKey: Key.wallpaperHomeRequested)
        }
    }

    /// Forgets the Home Screen image so the next run sets it again (after the user changed the design).
    static func invalidateHome() {
        d.removeObject(forKey: Key.wallpaperHomeApplied)
        d.removeObject(forKey: Key.wallpaperHomeAppliedAt)
    }
}

/// What the Lock Screen tab tells the user about the automation.
enum WallpaperHealth: Equatable {
    /// The shortcut has never finished.
    case notSetUp
    /// The shortcut made an image that iOS never applied (the user may have to pick it in Settings).
    case notApplied
    /// An old copy of the shortcut is installed.
    case legacyShortcut
    /// The last refresh is more than a day old: the automation probably stopped.
    case stale(Date)
    /// Tasks, events or the design changed since the wallpaper was drawn.
    case outdated(Date)
    /// Up to date; `automated` tells whether an automation (not only manual runs) was seen.
    case ok(Date, automated: Bool)

    static func current(contentDigest: String?) -> WallpaperHealth {
        guard let applied = WallpaperRunState.lastApplied else {
            return WallpaperRunState.isGeneratedButNotApplied ? .notApplied : .notSetUp
        }
        if WallpaperRunState.isGeneratedButNotApplied { return .notApplied }
        if WallpaperRunState.isLegacyShortcut { return .legacyShortcut }
        if Date().timeIntervalSince(applied) > 26 * 3600 { return .stale(applied) }
        if let contentDigest, let drawn = WallpaperRunState.appliedDigest, drawn != contentDigest {
            return .outdated(applied)
        }
        return .ok(applied, automated: WallpaperRunState.isAutomationDetected)
    }
}
