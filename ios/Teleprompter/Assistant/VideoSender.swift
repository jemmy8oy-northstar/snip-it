import Foundation
import NoteUpload

/// Sends finished videos to his notes bucket in the background. A video is deleted from the phone
/// only once the bucket has it; until then it waits in the outbox and is tried again when the app
/// is next opened. Everything here runs on the main queue.
final class VideoSender: NSObject, ObservableObject, URLSessionDataDelegate {
    static let shared = VideoSender()

    /// How the last video ended: sent, or kept and why.
    @Published private(set) var status: String?
    /// Videos on their way to the bucket, by file name, including any that iOS carried on with
    /// while the app was closed.
    @Published private(set) var sending: Set<String> = []
    /// Set when iOS woke the app for a finished upload; called once it has been dealt with.
    var whenDone: (() -> Void)?

    /// The video being filmed right now, which must not be sent until it is finished.
    private var filming: String?
    private let folder = URL.documentsDirectory
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: "uk.co.balenthiran.jamesai.videos")
        configuration.sessionSendsLaunchEvents = true
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()

    private override init() {
        super.init()
        _ = session // reconnects to uploads that carried on while the app was closed
    }

    /// Where a new video is filmed. It is already in the outbox, so a call or a crash part-way
    /// through still leaves whatever was filmed to be sent.
    func newVideo() -> URL {
        let name = Outbox.fileName(startedAt: .now)
        filming = name
        return folder.appending(path: name)
    }

    func finishedFilming() {
        filming = nil
        sendWaiting()
    }

    /// Sends every waiting video that is not already on its way.
    func sendWaiting() {
        session.getAllTasks { tasks in
            DispatchQueue.main.async {
                // Asked here, not when iOS listed them: one that failed in between must be tried
                // again, not counted as sending for ever.
                let running = tasks.filter { $0.state != .completed }.compactMap(\.taskDescription)
                self.send(alreadyRunning: Set(running))
            }
        }
    }

    private func send(alreadyRunning running: Set<String>) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // A video that finished since iOS was asked is gone from the folder, so it is not counted.
        sending.formUnion(running.intersection(files.map(\.lastPathComponent)))
        for file in files where !sending.contains(file.lastPathComponent) && file.lastPathComponent != filming {
            guard let filmedAt = Outbox.startDate(of: file) else { continue }
            do {
                let (request, _) = try NoteUpload.request(studio: true, link: BucketLink.upload.value, file: file, at: filmedAt)
                let task = session.uploadTask(with: request, fromFile: file)
                // The name, not the path: iOS can move an app's folder between launches.
                task.taskDescription = file.lastPathComponent
                sending.insert(file.lastPathComponent)
                task.resume()
                status = nil
            } catch {
                status = "Your video is kept on this phone. \(error.localizedDescription)"
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let name = task.taskDescription else { return }
        sending.remove(name)
        let file = folder.appending(path: name)
        let code = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        if error == nil, NoteUpload.succeeded(status: code) {
            try? FileManager.default.removeItem(at: file)
            status = "Sent. The reply will be on GitHub."
        } else if FileManager.default.fileExists(atPath: file.path) {
            let reason = error?.localizedDescription ?? "The bucket answered \(code). Check the upload link."
            status = "Not sent, but kept on this phone. Reopen the app to try again. \(reason)"
        }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        whenDone?()
        whenDone = nil
    }
}
