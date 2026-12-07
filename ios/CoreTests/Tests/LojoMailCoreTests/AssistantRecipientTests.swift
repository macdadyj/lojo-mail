import XCTest
@testable import LojoMailCore

final class AssistantRecipientTests: XCTestCase {
    func testFlaggedAddressesComeFromTheServerFlagAndTheOrigin() throws {
        let view = try draft(
            to: [address("ada@example.com", .thread)],
            cc: [address("quoted-spy@outside.example", .assistant)],
            bcc: [address("blind-spy@outside.example", .assistant)],
            flagged: ["quoted-spy@outside.example", "blind-spy@outside.example"]
        )
        XCTAssertEqual(AssistantRecipientNotice.flagged(view), ["quoted-spy@outside.example", "blind-spy@outside.example"])
        let banner = AssistantRecipientNotice.banner(AssistantRecipientNotice.flagged(view), writer: "SI")
        XCTAssertTrue(banner.contains("quoted-spy@outside.example"))
        XCTAssertTrue(banner.contains("blind-spy@outside.example"))
        XCTAssertTrue(banner.contains("not on the original thread"))
        XCTAssertTrue(banner.contains("Confirm before you send"))
        XCTAssertFalse(banner.localizedCaseInsensitiveContains("removed"))
    }

    func testAThreadOrUserAddressIsNotFlagged() throws {
        let view = try draft(
            to: [address("ada@example.com", .thread)],
            cc: [address("clerk@firm.example", .user)],
            bcc: [],
            flagged: []
        )
        XCTAssertTrue(AssistantRecipientNotice.flagged(view).isEmpty)
    }

    func testOriginAloneIsEnoughWhenTheFlagIsMissing() throws {
        let json = """
        {"draft":{"id":"d","to":[{"email":"ada@example.com","origin":"thread"}],"cc":[{"email":"quoted-spy@outside.example","origin":"assistant"}],"subject":"Re","status":"suggested","origin":"ai","pgp":"auto","createdAt":"2026-10-15T00:00:00.000Z","updatedAt":"2026-10-15T00:00:00.000Z"},"text":"Hi"}
        """
        let view = try JSONDecoder().decode(DraftView.self, from: Data(json.utf8))
        XCTAssertNil(view.assistantAddedRecipients)
        XCTAssertEqual(AssistantRecipientNotice.flagged(view), ["quoted-spy@outside.example"])
        XCTAssertEqual(view.draft.origin.writer, "SI")
    }

    func testRemovingTheAddressClearsTheWarningAndBccIsPartOfTheComparison() {
        let fields = DraftFields(to: "ada@example.com", cc: "quoted-spy@outside.example", bcc: "blind-spy@outside.example", subject: "Re", text: "Hi")
        XCTAssertEqual(
            AssistantRecipientNotice.stillPresent(["quoted-spy@outside.example", "blind-spy@outside.example"], in: fields),
            ["quoted-spy@outside.example", "blind-spy@outside.example"]
        )
        var edited = fields
        edited.cc = ""
        edited.bcc = ""
        XCTAssertTrue(AssistantRecipientNotice.stillPresent(["quoted-spy@outside.example", "blind-spy@outside.example"], in: edited).isEmpty)
        XCTAssertEqual(fields.changed(comparedTo: edited), ["recipients (Cc)", "recipients (Bcc)"])
    }

    func testToolbarAndFormSendShareTheAssistantConfirmation() {
        let added = ["quoted-spy@outside.example", "blind-spy@outside.example"]
        XCTAssertEqual(AssistantRecipientNotice.confirmation(for: added), .assistantAdded)
        XCTAssertEqual(AssistantRecipientNotice.confirmation(for: []), .ordinary)
        let stillThere = DraftFields(
            to: "ada@example.com",
            cc: "quoted-spy@outside.example",
            bcc: "blind-spy@outside.example",
            subject: "Re",
            text: "Hi"
        )
        XCTAssertEqual(
            AssistantRecipientNotice.confirmation(for: AssistantRecipientNotice.stillPresent(added, in: stillThere)),
            .assistantAdded
        )
        var cleared = stillThere
        cleared.cc = ""
        cleared.bcc = ""
        XCTAssertEqual(
            AssistantRecipientNotice.confirmation(for: AssistantRecipientNotice.stillPresent(added, in: cleared)),
            .ordinary
        )
        XCTAssertEqual(AssistantRecipientNotice.confirmCancel, "Cancel")
    }

    func testConfirmNamesTheAddressesAndCancelIsTheDismissal() {
        let addresses = ["quoted-spy@outside.example"]
        XCTAssertEqual(AssistantRecipientNotice.confirmButton, "Send to these addresses")
        XCTAssertEqual(AssistantRecipientNotice.confirmCancel, "Cancel")
        XCTAssertNotEqual(AssistantRecipientNotice.confirmButton, AssistantRecipientNotice.confirmCancel)
        let message = AssistantRecipientNotice.confirmMessage(addresses, from: "lojo@cyberphysical.us")
        XCTAssertTrue(message.contains("quoted-spy@outside.example"))
        XCTAssertTrue(message.contains("Cancel leaves the draft unsent"))
        XCTAssertTrue(AssistantRecipientNotice.confirmTitle(addresses).contains("added for you"))
    }

    func testTheUITestDraftShowsBothAddedAddresses() throws {
        let view = try XCTUnwrap(try UITestFixtures.drafts().first { $0.id == UITestFixtures.assistantDraftId })
        XCTAssertEqual(view.draft.origin, .ai)
        XCTAssertEqual(AssistantRecipientNotice.flagged(view), ["quoted-spy@outside.example", "blind-spy@outside.example"])
        XCTAssertEqual(view.draft.bcc?.map(\.email), ["blind-spy@outside.example"])
        XCTAssertEqual(DraftFields(view).bccList, ["blind-spy@outside.example"])
    }

    private func address(_ email: String, _ origin: RecipientOrigin) -> Address {
        Address(email: email, origin: origin)
    }

    private func draft(to: [Address], cc: [Address], bcc: [Address], flagged: [String]) throws -> DraftView {
        var json = """
        {"draft":{"id":"d","to":\(addresses(to)),"cc":\(addresses(cc)),"bcc":\(addresses(bcc)),"subject":"Re","status":"suggested","origin":"ai","pgp":"auto","createdAt":"2026-10-15T00:00:00.000Z","updatedAt":"2026-10-15T00:00:00.000Z"},"text":"Hi","assistantAddedRecipients":\(list(flagged))}
        """
        json = json.replacingOccurrences(of: "\n", with: "")
        return try JSONDecoder().decode(DraftView.self, from: Data(json.utf8))
    }

    private func addresses(_ items: [Address]) -> String {
        let rows = items.map { item in
            #"{"email":"\#(item.email)","origin":"\#(item.origin?.rawValue ?? "")"}"#
        }
        return "[\(rows.joined(separator: ","))]"
    }

    private func list(_ items: [String]) -> String {
        "[\(items.map { "\"\($0)\"" }.joined(separator: ","))]"
    }
}
