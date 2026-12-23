import Productions
import ScriptFollower
import SwiftUI
import UIKit

@main
struct TeleprompterApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    private let store = ProductionStore(root: URL.documentsDirectory.appending(path: "Productions", directoryHint: .isDirectory))

    init() {
        adoptTheOldScriptAndTakes()
        startTheStudioSwitch()
        // The share extension reads the switch from the App Group (BEH-EDITION-5).
        SharedNotes.studio = UserDefaults.standard.bool(forKey: SettingKey.studio)
    }

    var body: some Scene {
        WindowGroup {
            TabView {
                ProductionsView(store: store)
                    .tabItem { Label("Productions", systemImage: "film.stack") }
                SettingsView()
                    .tabItem { Label("Settings", systemImage: "gear") }
            }
        }
    }

    /// Before productions there was one script, in settings, and one Takes directory. They
    /// become "My first production" the first time this build runs (BEH-PROD-1).
    private func adoptTheOldScriptAndTakes() {
        let defaults = UserDefaults.standard
        let script = defaults.string(forKey: SettingKey.legacyScript) ?? ""
        if (try? store.adopt(script: script, takes: TakeLibrary.legacyDirectory)) != nil {
            defaults.removeObject(forKey: SettingKey.legacyScript)
        }
    }

    /// The Studio switch is written once, the first time a build with it runs (BEH-EDITION-1).
    private func startTheStudioSwitch() {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: SettingKey.studio) == nil else { return }
        defaults.set(Studio.initialValue(snipItUser: defaults.string(forKey: SettingKey.snipItUser),
                                         hasPassword: Keychain.password != nil),
                     forKey: SettingKey.studio)
    }
}

/// Woken by iOS when an upload the share extension started has finished (BEH-EDITION-5), so a
/// failure is still told on the phone after the extension has gone.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier.hasPrefix(NoteSender.sessionPrefix) else { return completionHandler() }
        NoteSender.shared.reconnect(identifier, whenDone: completionHandler)
    }
}

/// Settings live in UserDefaults (and the password in the Keychain), read wherever they are needed.
enum SettingKey {
    /// The one script from before productions; read once, by the move into "My first production".
    static let legacyScript = "script"
    static let snipItURL = "snipItURL"
    static let snipItUser = "snipItUser"
    static let maxPause = "maxPauseSeconds"
    static let whisperModel = "whisperModel"
    static let speechModelFolders = "speechModelFolders"
    // Where the script sits, its size and its width (BEH-TELE-9).
    static let prompterPosition = "prompterPosition"
    static let prompterTextSize = "prompterTextSize"
    static let prompterWidth = "prompterWidth"
    /// Studio features on or off (BEH-EDITION-1); off is the general release, fully on the phone.
    static let studio = "studioEnabled"
}
