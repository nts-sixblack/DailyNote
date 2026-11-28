import Foundation
import SwiftData
import UserNotifications

/// Quiet notifications that a Shortcuts automation ("When I get a notification from DailyNote") turns into
/// a wallpaper refresh, the way Ink keeps its Lock Screen current (docs/Ink-lockscreen-reverse.md §5):
/// - one after the wallpaper's content changes (tasks ticked, edited, events moved), debounced;
/// - one every morning, so the new day shows up even when the app isn't opened.
/// "Confirm Wallpaper Applied" removes them again, so Notification Center stays clean.
@MainActor
enum WallpaperRefreshNotifier {
    /// The automation filters on this text, so it is not localized and must stay stable.
    static let marker = "DailyNote đã làm mới Lock Screen."
    static let title = "DailyNote · Lock Screen"

    private static let prefix = "dailynote.refresh."
    private static let changeID = prefix + "change"
    private static let morningID = prefix + "morning"
    nonisolated static let thread = "dailynote.wallpaper-refresh"
    /// Waits this long after the last change, so ticking off several tasks triggers one refresh.
    static let debounce: TimeInterval = 20

    static var isEnabled: Bool {
        get { UserDefaults.shared.bool(forKey: AppConstants.Key.refreshNotifications) }
        set { UserDefaults.shared.set(newValue, forKey: AppConstants.Key.refreshNotifications) }
    }

    /// Minute of the day for the morning refresh (default 6:00).
    static var morningMinute: Int {
        get { UserDefaults.shared.object(forKey: AppConstants.Key.refreshMorningMinute) as? Int ?? 6 * 60 }
        set {
            UserDefaults.shared.set(newValue, forKey: AppConstants.Key.refreshMorningMinute)
            if isEnabled { scheduleMorning() }
        }
    }

    /// Turns the notifications on (asking for permission) or off. Returns whether they are on.
    @discardableResult
    static func setEnabled(_ on: Bool) async -> Bool {
        guard on else {
            isEnabled = false
            let center = UNUserNotificationCenter.current()
            center.removePendingNotificationRequests(withIdentifiers: [changeID, morningID])
            await clearDelivered()
            return false
        }
        let granted = await NotificationService.shared.requestAuthorization()
        isEnabled = granted
        if granted { scheduleMorning() }
        return granted
    }

    /// Re-arms the morning notification (after launch or a time change).
    static func scheduleMorning() {
        #if os(iOS)
        guard isEnabled else { return }
        let content = makeContent(String(localized: "Ngày mới đã sẵn sàng."))
        var time = DateComponents()
        time.hour = morningMinute / 60
        time.minute = morningMinute % 60
        UNUserNotificationCenter.current().add(UNNotificationRequest(
            identifier: morningID, content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
        ))
        #endif
    }

    /// Call after anything the wallpaper shows may have changed. Schedules (or pushes back) the change
    /// notification when what a wallpaper drawn now would show differs from the one last generated.
    static func contentChanged(context: ModelContext) {
        #if os(iOS)
        guard isEnabled, WallpaperShortcut.isInstalled else { return }
        let config = WallpaperConfig.load()
        let content = WallpaperContent.current(context: context, config: config)
        let digest = content.digest(config: config)
        let center = UNUserNotificationCenter.current()
        guard digest != WallpaperRunState.generatedDigest else {
            // Back to what the Lock Screen already shows: nothing to refresh.
            center.removePendingNotificationRequests(withIdentifiers: [changeID])
            return
        }
        guard digest != UserDefaults.shared.string(forKey: AppConstants.Key.refreshNotifiedDigest) else { return }
        UserDefaults.shared.set(digest, forKey: AppConstants.Key.refreshNotifiedDigest)
        // Same identifier: re-adding replaces the pending one, which debounces bursts of edits.
        center.add(UNNotificationRequest(
            identifier: changeID, content: makeContent(content.summary + "."),
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: debounce, repeats: false)
        ))
        #endif
    }

    /// Removes delivered refresh notifications (called when the shortcut confirms it set the wallpaper).
    nonisolated static func clearDelivered() async {
        let center = UNUserNotificationCenter.current()
        let delivered = await center.deliveredNotifications()
        let ids = delivered.map(\.request.identifier).filter { $0.hasPrefix("dailynote.refresh.") }
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    private static func makeContent(_ lead: String) -> UNMutableNotificationContent {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "\(lead) \(marker)"
        content.threadIdentifier = thread
        content.sound = nil
        content.interruptionLevel = .passive
        content.relevanceScore = 0
        return content
    }
}
