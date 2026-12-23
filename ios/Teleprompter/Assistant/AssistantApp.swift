import NoteUpload
import Security
import SwiftUI
import UIKit

/// James AI (claude-code-bot#170). One job: his questions stay on screen while he films, and the
/// video uploads itself when he stops. The answers come back on GitHub, not in here.
@main
struct AssistantApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { FilmView() }
    }
}

/// iOS wakes the app here when an upload ended while it was closed.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        VideoSender.shared.whenDone = completionHandler
    }
}

/// The two bucket links he pastes once. Each works like a password, so they live in the Keychain.
enum BucketLink: String {
    case upload
    case questions

    var value: String {
        get {
            var lookup = query
            lookup[kSecReturnData as String] = true
            lookup[kSecMatchLimit as String] = kSecMatchLimitOne
            var item: CFTypeRef?
            guard SecItemCopyMatching(lookup as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return "" }
            return String(decoding: data, as: UTF8.self)
        }
        nonmutating set {
            SecItemDelete(query as CFDictionary)
            guard !newValue.isEmpty else { return }
            var add = query
            add[kSecValueData as String] = Data(newValue.utf8)
            // Readable after the first unlock, so an upload ending with the phone locked still works.
            add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
            SecItemAdd(add as CFDictionary, nil)
        }
    }

    private var query: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "uk.co.balenthiran.jamesai",
            kSecAttrAccount as String: rawValue,
        ]
    }
}

struct LinksView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var upload = BucketLink.upload.value
    @State private var questions = BucketLink.questions.value

    var body: some View {
        NavigationStack {
            Form {
                Section("Upload link") {
                    SecureField("Ends in /o/", text: $upload)
                    problem(upload) { _ = try NoteUpload.link($0) }
                }
                Section("Questions link") {
                    SecureField("Ends in /o/questions.json", text: $questions)
                    problem(questions) { _ = try QuestionList.link($0) }
                }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .navigationTitle("Links")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done") {
                    BucketLink.upload.value = upload.trimmingCharacters(in: .whitespacesAndNewlines)
                    BucketLink.questions.value = questions.trimmingCharacters(in: .whitespacesAndNewlines)
                    dismiss()
                }
            }
        }
    }

    @ViewBuilder
    private func problem(_ text: String, check: (String) throws -> Void) -> some View {
        if !text.isEmpty, let reason = reason(against: text, check) {
            Text(reason).font(.caption).foregroundStyle(.red)
        }
    }

    private func reason(against text: String, _ check: (String) throws -> Void) -> String? {
        do {
            try check(text)
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
