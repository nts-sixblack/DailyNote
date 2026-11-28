import AppIntents
import Foundation

/// The bundled "DailyNote Lock Screen" shortcut, shared so the widget extension's control can run it too.
enum WallpaperShortcut {
    /// Name of the bundled shortcut. `shortcuts://run-shortcut` looks it up by this name.
    static let name = "DailyNote Lock Screen"

    /// Runs the shortcut and comes back to the Lock Screen tab when it finishes;
    /// if it fails (e.g. the shortcut isn't installed) the app opens the setup guide.
    static var runURL: URL {
        var c = URLComponents(string: "shortcuts://x-callback-url/run-shortcut")!
        c.queryItems = [
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "x-success", value: callbackURL(.lockScreen)),
            URLQueryItem(name: "x-error", value: callbackURL(.lockScreenSetup)),
        ]
        return c.url!
    }

    private static func callbackURL(_ link: DeepLink) -> String {
        var c = URLComponents(url: link.url, resolvingAgainstBaseURL: false)!
        c.scheme = AppConstants.callbackScheme
        return c.url!.absoluteString
    }

    /// True once the shortcut has finished at least once ("Confirm Wallpaper Applied" ran).
    static var isInstalled: Bool {
        UserDefaults.shared.object(forKey: AppConstants.Key.wallpaperAppliedAt) != nil
    }

    /// Remembers that the next run was started by the user (app button, control, Siri), not an automation.
    static func markAppTriggered() {
        UserDefaults.shared.set(Date().timeIntervalSince1970, forKey: AppConstants.Key.wallpaperAppTriggeredAt)
    }
}

/// "Refresh Lock Screen": runs the wallpaper shortcut from Siri, Spotlight, the Action button or a control.
/// Before the shortcut has ever run it opens the setup guide instead.
struct RefreshLockScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "Cập nhật Lock Screen"
    static let description = IntentDescription("Chạy phím tắt DailyNote để vẽ lại việc cần làm, lịch và ghi chú lên hình nền Lock Screen.")

    init() {}

    func perform() async throws -> some IntentResult & OpensIntent {
        guard WallpaperShortcut.isInstalled else {
            return .result(opensIntent: OpenURLIntent(DeepLink.lockScreenSetup.url))
        }
        WallpaperShortcut.markAppTriggered()
        return .result(opensIntent: OpenURLIntent(WallpaperShortcut.runURL))
    }
}
