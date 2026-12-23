import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Where a video or recording shared to Yours Studio goes (BEH-EDITION-5): the same notes bucket
/// his clips Shortcut uploads to, named the way that Shortcut names them, so the bot's existing
/// transcription picks it up with nothing changed on that side.
///
/// The link is his Shortcut's write PAR (a pre-authenticated request on the bucket). He pastes it
/// into Settings once; it stays on his phone and is never committed.
public enum NoteUpload {
    /// LocalizedError, so `localizedDescription` is the sentence below and not "error 0".
    public enum Problem: LocalizedError, Equatable, CustomStringConvertible {
        public var errorDescription: String? { description }

        /// BEH-EDITION-2: with Studio off, nothing leaves the phone.
        case studioOff
        case noLink
        case badLink
        case unsupported(fileExtension: String)

        public var description: String {
            switch self {
            case .studioOff:
                return "Studio is off, so nothing is sent. Turn on Studio features in Yours Studio's Settings."
            case .noLink:
                return "No notes link yet. Paste your upload link into Yours Studio's Settings."
            case .badLink:
                return "That notes link isn't a bucket upload link. Paste the one your Shortcut uses, ending in /o/."
            case .unsupported(let ext):
                return "Yours Studio can't send a .\(ext) file to your notes."
            }
        }
    }

    /// The kinds the bot transcribes (claude-code-bot tools/clips.js), with the type each is sent as.
    public static let contentTypes: [String: String] = [
        "mov": "video/quicktime",
        "mp4": "video/mp4",
        "m4v": "video/x-m4v",
        "webm": "video/webm",
        "mkv": "video/x-matroska",
        "m4a": "audio/mp4",
        "mp3": "audio/mpeg",
        "wav": "audio/wav",
    ]

    /// The bucket link, checked. A bucket PAR ends in `/o/`; one pasted without the final slash is
    /// accepted, and anything else (an object's own link, a web page) is refused rather than
    /// uploaded somewhere he would never look.
    public static func link(_ text: String) throws -> URL {
        var trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Problem.noLink }
        if trimmed.hasSuffix("/o") { trimmed += "/" }
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false,
              url.query == nil,
              trimmed.contains("/p/"),
              trimmed.hasSuffix("/o/")
        else { throw Problem.badLink }
        return url
    }

    /// `2026-11-19-22:28:27.mov`: his Shortcut's naming, in the phone's own time zone.
    public static func objectName(at date: Date, fileExtension: String, timeZone: TimeZone = .current) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let c = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        func two(_ n: Int?) -> String { String(format: "%02d", n ?? 0) }
        let stamp = "\(String(format: "%04d", c.year ?? 0))-\(two(c.month))-\(two(c.day))-\(two(c.hour)):\(two(c.minute)):\(two(c.second))"
        return "\(stamp).\(fileExtension.lowercased())"
    }

    /// The PUT that sends one shared file. The body is the file itself, streamed by the caller's
    /// upload task, so a video never passes through memory.
    public static func request(studio: Bool, link text: String, file: URL, at date: Date,
                               timeZone: TimeZone = .current) throws -> (request: URLRequest, objectName: String) {
        guard studio else { throw Problem.studioOff }
        let base = try link(text)
        let ext = file.pathExtension.lowercased()
        guard let type = contentTypes[ext] else { throw Problem.unsupported(fileExtension: ext) }
        let name = objectName(at: date, fileExtension: ext, timeZone: timeZone)
        // The colon is kept literal, as his Shortcut sends it. `.urlPathAllowed` keeps it on iOS
        // but encodes it on Linux, so the set is spelled out and both agree.
        let encoded = name.addingPercentEncoding(withAllowedCharacters: Self.nameAllowed) ?? name
        guard let url = URL(string: base.absoluteString + encoded) else { throw Problem.badLink }
        var request = URLRequest(url: url)
        request.httpMethod = "PUT"
        request.setValue(type, forHTTPHeaderField: "Content-Type")
        return (request, name)
    }

    private static let nameAllowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~:")

    /// Whether the bucket took it. A PAR answers 200 to a good PUT; anything else is a failure he
    /// is told about on the phone, rather than a note that never arrives.
    public static func succeeded(status: Int) -> Bool {
        (200..<300).contains(status)
    }
}
