import Foundation

/// The questions the bot wants answered on camera (claude-code-bot#170). It overwrites one
/// `questions.json` in the notes bucket; James AI shows them over the camera while he films.
public struct QuestionList: Codable, Equatable, Sendable {
    public let questions: [String]

    public init(questions: [String]) {
        self.questions = questions
    }

    /// The link to read `questions.json` with: a read-only pre-authenticated request on that one
    /// object. The upload link is refused, because it cannot read, and so is any other object's.
    public static func link(_ text: String) throws -> URL {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              url.scheme?.lowercased() == "https",
              url.host?.isEmpty == false,
              url.query == nil,
              trimmed.contains("/p/"),
              trimmed.hasSuffix("/o/questions.json")
        else { throw BadLink() }
        return url
    }

    /// Blank questions are dropped, so he never swipes to an empty card.
    public static func parse(_ data: Data) throws -> QuestionList {
        let list = try JSONDecoder().decode(QuestionList.self, from: data)
        return QuestionList(questions: list.questions
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty })
    }

    public struct BadLink: LocalizedError, Equatable {
        public init() {}
        public var errorDescription: String? {
            "That isn't the questions link. Paste the read link that ends in /o/questions.json."
        }
    }
}

/// The name a finished video waits under until the bucket has it. It carries when filming began,
/// so a video sent again later still goes up under the same name.
public enum Outbox {
    public static func fileName(startedAt date: Date) -> String {
        "\(Int(date.timeIntervalSince1970)).mov"
    }

    /// When filming began, or nil for a file this app did not put there.
    public static func startDate(of file: URL) -> Date? {
        guard file.pathExtension == "mov",
              let seconds = Int(file.deletingPathExtension().lastPathComponent) else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(seconds))
    }
}
