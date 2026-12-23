import Foundation
import XCTest
@testable import NoteUpload

/// claude-code-bot#170: his questions are on screen while he films, and no video is lost.
final class QuestionListTests: XCTestCase {
    private let bucket = "https://objectstorage.uk-london-1.oraclecloud.com/p/TOKEN/n/ns/b/northstar-clips/o/"

    func testReadsTheFileTheBotWrites() throws {
        let json = #"{"updated":"2026-12-23T22:30:00Z","questions":["Is this enough?","  Who stitches?\n"]}"#
        XCTAssertEqual(try QuestionList.parse(Data(json.utf8)).questions, ["Is this enough?", "Who stitches?"])
    }

    func testABlankQuestionIsDropped() throws {
        XCTAssertEqual(try QuestionList.parse(Data(#"{"questions":[" ","One?"]}"#.utf8)).questions, ["One?"])
    }

    func testAnErrorPageIsNotAnEmptyList() {
        XCTAssertThrowsError(try QuestionList.parse(Data("<html>".utf8)))
        XCTAssertThrowsError(try QuestionList.parse(Data(#"{"code":"NotAuthenticated"}"#.utf8)))
    }

    func testTheReadLinkIsAccepted() throws {
        XCTAssertEqual(try QuestionList.link(" \(bucket)questions.json\n").absoluteString, bucket + "questions.json")
    }

    func testAnyOtherLinkIsRefused() {
        for bad in [bucket, bucket + "clip.mov", "http://example.com/p/T/o/questions.json", "https://example.com/o/questions.json", ""] {
            XCTAssertThrowsError(try QuestionList.link(bad), bad) { XCTAssertEqual($0 as? QuestionList.BadLink, .init()) }
        }
    }

    func testAVideoSentAgainKeepsItsName() throws {
        let started = Date(timeIntervalSince1970: 1_795_127_307)
        let file = URL(fileURLWithPath: "/tmp").appendingPathComponent(Outbox.fileName(startedAt: started))
        XCTAssertEqual(Outbox.startDate(of: file), started)
        let london = TimeZone(identifier: "Europe/London")!
        XCTAssertEqual(try NoteUpload.request(studio: true, link: bucket, file: file, at: XCTUnwrap(Outbox.startDate(of: file)),
                                              timeZone: london).objectName, "2026-11-19-22:28:27.mov")
    }

    func testAFileItDidNotPutThereIsLeftAlone() {
        XCTAssertNil(Outbox.startDate(of: URL(fileURLWithPath: "/tmp/holiday.mov")))
        XCTAssertNil(Outbox.startDate(of: URL(fileURLWithPath: "/tmp/1795127307.txt")))
    }
}
