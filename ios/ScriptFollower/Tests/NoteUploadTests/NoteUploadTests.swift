import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import NoteUpload

/// BEH-EDITION-5: a video shared to Yours Studio goes to his notes bucket, named like his Shortcut's.
final class NoteUploadTests: XCTestCase {
    private let par = "https://objectstorage.uk-london-1.oraclecloud.com/p/TOKEN/n/ns/b/northstar-clips/o/"
    private let london = TimeZone(identifier: "Europe/London")!
    // 2026-11-19 22:28:27 UTC, which is GMT in London.
    private let date = Date(timeIntervalSince1970: 1_795_127_307)

    func testTheNameMatchesHisShortcutSoTheBotPicksItUp() {
        XCTAssertEqual(NoteUpload.objectName(at: date, fileExtension: "MOV", timeZone: london), "2026-11-19-22:28:27.mov")
    }

    func testTheNameIsInThePhonesOwnTimeZone() {
        let summer = Date(timeIntervalSince1970: 1_782_000_000) // 2026-06-21 00:00:00 UTC
        XCTAssertEqual(NoteUpload.objectName(at: summer, fileExtension: "m4a", timeZone: london), "2026-06-21-01:00:00.m4a")
    }

    func testASharedVideoIsAPutToTheBucketWithItsType() throws {
        let (request, name) = try NoteUpload.request(studio: true, link: par, file: URL(fileURLWithPath: "/tmp/IMG_0001.MOV"),
                                                     at: date, timeZone: london)
        XCTAssertEqual(name, "2026-11-19-22:28:27.mov")
        XCTAssertEqual(request.httpMethod, "PUT")
        XCTAssertEqual(request.url?.absoluteString, par + "2026-11-19-22:28:27.mov")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "video/quicktime")
    }

    func testAVoiceMemoGoesTheSameWay() throws {
        let (request, _) = try NoteUpload.request(studio: true, link: par, file: URL(fileURLWithPath: "/tmp/New Recording.m4a"),
                                                  at: date, timeZone: london)
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "audio/mp4")
        XCTAssertTrue(request.url!.absoluteString.hasSuffix("/o/2026-11-19-22:28:27.m4a"))
    }

    func testWithStudioOffNothingIsSent() {
        XCTAssertThrowsError(try NoteUpload.request(studio: false, link: par, file: URL(fileURLWithPath: "/tmp/a.mov"), at: date)) {
            XCTAssertEqual($0 as? NoteUpload.Problem, .studioOff)
        }
    }

    func testWithNoLinkItSaysWhereToPasteOne() {
        XCTAssertThrowsError(try NoteUpload.link("  \n")) { XCTAssertEqual($0 as? NoteUpload.Problem, .noLink) }
    }

    func testALinkMissingItsFinalSlashIsAccepted() throws {
        XCTAssertEqual(try NoteUpload.link(String(par.dropLast()) + "\n").absoluteString, par)
    }

    func testALinkThatIsNotABucketUploadIsRefused() {
        for bad in [
            "http://objectstorage.uk-london-1.oraclecloud.com/p/TOKEN/n/ns/b/northstar-clips/o/", // not https
            "https://objectstorage.uk-london-1.oraclecloud.com/n/ns/b/northstar-clips/o/", // not a PAR
            "https://objectstorage.uk-london-1.oraclecloud.com/p/TOKEN/n/ns/b/northstar-clips/o/clip.mov", // one object
            "https://balenthiran.co.uk/snipit/",
            "not a link",
        ] {
            XCTAssertThrowsError(try NoteUpload.link(bad), bad) { XCTAssertEqual($0 as? NoteUpload.Problem, .badLink, bad) }
        }
    }

    func testAKindTheBotCannotTranscribeIsRefused() {
        XCTAssertThrowsError(try NoteUpload.request(studio: true, link: par, file: URL(fileURLWithPath: "/tmp/photo.heic"), at: date)) {
            XCTAssertEqual($0 as? NoteUpload.Problem, .unsupported(fileExtension: "heic"))
        }
    }

    func testEachProblemReadsAsASentenceOnThePhone() {
        XCTAssertEqual((NoteUpload.Problem.noLink as Error).localizedDescription, NoteUpload.Problem.noLink.description)
        XCTAssertTrue(NoteUpload.Problem.studioOff.description.contains("Settings"))
    }

    func testOnlyA2xxIsSuccess() {
        XCTAssertTrue(NoteUpload.succeeded(status: 200))
        XCTAssertFalse(NoteUpload.succeeded(status: 0))
        XCTAssertFalse(NoteUpload.succeeded(status: 404))
        XCTAssertFalse(NoteUpload.succeeded(status: 500))
    }
}
