import UIKit

/// Yours Studio in the share sheet (BEH-EDITION-5). Choosing it is the last thing he waits for:
/// the file is copied to the App Group, handed to a background upload, and the sheet closes.
final class ShareViewController: UIViewController {
    private let label = UILabel()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        label.text = "Sending to your notes…"
        label.font = .preferredFont(forTextStyle: .headline)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: view.layoutMarginsGuide.leadingAnchor),
            label.trailingAnchor.constraint(lessThanOrEqualTo: view.layoutMarginsGuide.trailingAnchor),
        ])
        Task { @MainActor in await send() }
    }

    @MainActor private func send() async {
        let attachments = (extensionContext?.inputItems as? [NSExtensionItem] ?? []).flatMap { $0.attachments ?? [] }
        var held = 0.8
        do {
            guard let provider = attachments.first else { throw SharedNotes.NotAVideo() }
            let file = try await SharedNotes.receive(provider)
            do {
                _ = try NoteSender.shared.send(file)
            } catch {
                try? FileManager.default.removeItem(at: file)
                throw error
            }
            label.text = "Sent. It carries on in the background."
        } catch {
            // Said here, in the sheet, because nothing was sent; he can read it before it closes.
            label.text = error.localizedDescription
            held = 3
        }
        try? await Task.sleep(for: .seconds(held))
        extensionContext?.completeRequest(returningItems: nil)
    }
}
