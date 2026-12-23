import Foundation
import NoteUpload
import Security
import UniformTypeIdentifiers
import UserNotifications

/// Sending a shared video to his notes bucket in the background (BEH-EDITION-5). Built into both
/// the app and the share extension: the extension starts the upload and closes, iOS carries it on,
/// and whichever of the two is running when it ends hears how it went.
enum SharedNotes {
    /// The App Group both targets belong to. The extension's file has to sit here, because iOS
    /// uploads it after the extension has gone, and the extension's own folder goes with it.
    static let group = "group.uk.co.balenthiran.yourstudio"

    /// The Studio switch, mirrored here by the app, since the extension cannot read the app's own
    /// settings. Missing counts as off (BEH-EDITION-2): nothing leaves the phone until he says so.
    static var studio: Bool {
        get { UserDefaults(suiteName: group)?.bool(forKey: "studioEnabled") ?? false }
        set { UserDefaults(suiteName: group)?.set(newValue, forKey: "studioEnabled") }
    }

    /// His Shortcut's upload link, in the Keychain, shared with the extension through the App Group.
    static var link: String? {
        get {
            var lookup = query
            lookup[kSecReturnData as String] = true
            lookup[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
                return nil
            }
            return String(decoding: data, as: UTF8.self)
        }
        set {
            SecItemDelete(query as CFDictionary)
            guard let newValue, !newValue.isEmpty else { return }
            var add = query
            add[kSecValueData as String] = Data(newValue.utf8)
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    private static let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "uk.co.balenthiran.yourstudio",
        kSecAttrAccount as String: "notes-link",
        kSecAttrAccessGroup as String: group,
    ]

    struct NotAVideo: LocalizedError {
        var errorDescription: String? { "Only a video or a recording can go to your notes." }
    }

    struct NoGroup: LocalizedError {
        var errorDescription: String? { "Yours Studio can't reach its shared folder, so nothing was sent." }
    }

    /// Where a shared file waits while iOS uploads it.
    static func outbox() throws -> URL {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw NoGroup()
        }
        let outbox = container.appending(path: "Outbox", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: outbox, withIntermediateDirectories: true)
        return outbox
    }
}

/// Owns the background sessions and hears how each upload ended. One delegate on the main queue,
/// so its bookkeeping needs no locks.
final class NoteSender: NSObject, URLSessionDataDelegate {
    static let shared = NoteSender()
    static let sessionPrefix = "uk.co.balenthiran.yourstudio.notes."

    private var sessions: [String: URLSession] = [:]
    private var finished: [String: () -> Void] = [:]

    /// Starts the upload of a file already in the outbox. Throws, before anything is sent, if Studio
    /// is off, there is no link, or the bot cannot transcribe the file.
    func send(_ file: URL, at date: Date = .now) throws -> String {
        let (request, name) = try NoteUpload.request(studio: SharedNotes.studio, link: SharedNotes.link ?? "", file: file, at: date)
        // One session per upload: the app may be holding another while the extension starts this.
        let task = session(SharedNotes.sessionIdentifier()).uploadTask(with: request, fromFile: file)
        task.taskDescription = file.path
        task.resume()
        return name
    }

    /// The app is woken because a session the extension started has news.
    func reconnect(_ identifier: String, whenDone: @escaping () -> Void) {
        finished[identifier] = whenDone
        _ = session(identifier)
    }

    private func session(_ identifier: String) -> URLSession {
        if let existing = sessions[identifier] { return existing }
        let configuration = URLSessionConfiguration.background(withIdentifier: identifier)
        configuration.sharedContainerIdentifier = SharedNotes.group
        configuration.sessionSendsLaunchEvents = true
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
        sessions[identifier] = session
        return session
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let path = task.taskDescription {
            try? FileManager.default.removeItem(atPath: path)
        }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        if let error {
            Self.tell("Your note didn't send", error.localizedDescription)
        } else if !NoteUpload.succeeded(status: status) {
            Self.tell("Your note didn't send", "The bucket answered \(status). Check the upload link in Settings, then share it again.")
        }
        session.finishTasksAndInvalidate()
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        guard let identifier = session.configuration.identifier else { return }
        sessions[identifier] = nil
        finished.removeValue(forKey: identifier)?()
    }

    /// A failed upload is told on the phone, rather than left as a note that never arrives.
    static func tell(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }
}

extension SharedNotes {
    static func sessionIdentifier() -> String { NoteSender.sessionPrefix + UUID().uuidString }

    /// Copies a shared item into the outbox. The file iOS hands over only lives for the handler.
    static func receive(_ provider: NSItemProvider) async throws -> URL {
        guard let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .audiovisualContent) == true }) else {
            throw NotAVideo()
        }
        let outbox = try outbox()
        return try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                guard let url else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    return
                }
                let ext = url.pathExtension.isEmpty ? (UTType(type)?.preferredFilenameExtension ?? "mov") : url.pathExtension
                let kept = outbox.appending(path: UUID().uuidString).appendingPathExtension(ext.lowercased())
                do {
                    try FileManager.default.copyItem(at: url, to: kept)
                    continuation.resume(returning: kept)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
