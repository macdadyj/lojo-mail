import XCTest
@testable import LojoMailCore

final class ComposeChromeTests: XCTestCase {
    func testFieldOrderWalksToThenCcThenSubjectThenMessage() {
        XCTAssertEqual(ComposeChrome.nextField(.to), .cc)
        XCTAssertEqual(ComposeChrome.nextField(.cc), .bcc)
        XCTAssertEqual(ComposeChrome.nextField(.bcc), .subject)
        XCTAssertEqual(ComposeChrome.nextField(.subject), .body)
        XCTAssertNil(ComposeChrome.nextField(.body))
        XCTAssertNil(ComposeChrome.nextField(nil))
        XCTAssertEqual(ComposeChrome.previousField(.body), .subject)
        XCTAssertEqual(ComposeChrome.previousField(.subject), .bcc)
        XCTAssertEqual(ComposeChrome.previousField(.bcc), .cc)
        XCTAssertEqual(ComposeChrome.previousField(.cc), .to)
        XCTAssertNil(ComposeChrome.previousField(.to))
        XCTAssertEqual(ComposeField.allCases.map(\.accessibilityLabel), ["To", "Cc", "Bcc", "Subject", "Message"])
    }

    func testAssistantBannerAndSendIdentifiersDoNotCollide() {
        let identifiers = [
            ComposeChrome.assistantBannerIdentifier,
            ComposeChrome.assistantBannerTextIdentifier,
            ComposeChrome.approveAndSendIdentifier,
            ComposeChrome.approveAndSendToolbarIdentifier,
        ]
        XCTAssertEqual(Set(identifiers).count, identifiers.count)
        XCTAssertEqual(ComposeChrome.assistantBannerIdentifier, "compose.assistant-recipients")
        XCTAssertEqual(ComposeChrome.assistantBannerTextIdentifier, "compose.assistant-recipients.text")
        XCTAssertEqual(ComposeChrome.approveAndSendIdentifier, "compose.send")
        XCTAssertNotEqual(ComposeChrome.approveAndSendIdentifier, ComposeChrome.approveAndSendToolbarIdentifier)
    }

    func testEditorGrowsForAccessibilitySizesAndDoesNotSend() {
        XCTAssertGreaterThan(ComposeChrome.editorMinHeight(accessibilitySize: true), ComposeChrome.editorMinHeight(accessibilitySize: false))
        XCTAssertGreaterThan(ComposeChrome.bodyLineSpacing, 0)
        XCTAssertEqual(ComposeChrome.placeholder, "Write your message")
        XCTAssertFalse(ComposeChrome.approvalNote.localizedCaseInsensitiveContains("auto-send"))
        XCTAssertTrue(ComposeChrome.approvalNote.contains("approve"))
    }
}
