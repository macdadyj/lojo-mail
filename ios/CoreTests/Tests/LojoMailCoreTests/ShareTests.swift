import XCTest
@testable import LojoMailCore

final class ShareTests: XCTestCase {
    private let shown = "The north gate is back online. No action needed."
    private let snippet = "The north gate is back online."

    func testFullMessageUsesTheOpenBodyAndClassifiesAttachments() throws {
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xD9])
        let notes = Data("North gate notes.\n".utf8)
        let payload = try XCTUnwrap(MessageShare.payload(
            senderName: "Ada",
            senderEmail: "ada@example.com",
            subject: "Gate sensor",
            snippet: snippet,
            body: .shown(shown),
            choice: .fullMessage,
            attachments: [
                MessageShare.AttachmentBytes(filename: "../gate.jpg", contentType: "image/jpeg; charset=binary", data: jpeg),
                MessageShare.AttachmentBytes(filename: "Gate notes.txt", contentType: "text/plain", data: notes),
                MessageShare.AttachmentBytes(filename: "empty.pdf", contentType: "application/pdf", data: Data()),
                MessageShare.AttachmentBytes(filename: "diagram.svg", contentType: "image/svg+xml", data: Data("<svg/>".utf8)),
            ]
        ))
        XCTAssertTrue(payload.includesShownBody)
        XCTAssertFalse(payload.includesSelection)
        XCTAssertEqual(payload.text, """
        From: Ada <ada@example.com>
        Subject: Gate sensor

        \(shown)
        """)
        XCTAssertEqual(payload.imageCount, 1)
        XCTAssertEqual(payload.fileCount, 2)
        guard case .image(let image, let imageName, let imageType) = payload.items[1] else {
            return XCTFail("expected an image item")
        }
        XCTAssertEqual(image, jpeg)
        XCTAssertEqual(imageName, "gate.jpg")
        XCTAssertEqual(imageType, "image/jpeg")
        guard case .file(let file, let fileName, _) = payload.items[2] else {
            return XCTFail("expected the notes as a file")
        }
        XCTAssertEqual(file, notes)
        XCTAssertEqual(fileName, "Gate notes.txt")
        guard case .file(_, let svgName, let svgType) = payload.items[3] else {
            return XCTFail("expected the svg as a file")
        }
        XCTAssertEqual(svgName, "diagram.svg")
        XCTAssertEqual(svgType, "image/svg+xml")
        XCTAssertEqual(MessageShare.delivery(of: payload.items[0]), .memoryText(try XCTUnwrap(payload.text)))
        XCTAssertEqual(MessageShare.delivery(of: payload.items[1]), .memoryImage(jpeg, filename: "gate.jpg"))
        if case .memoryText(let text) = MessageShare.delivery(of: payload.items[0]) {
            XCTAssertFalse(text.contains("file:"))
            XCTAssertFalse(text.contains("/tmp"))
            XCTAssertFalse(text.contains("attachments"))
        }
    }

    func testSelectionIsOnlyTheHighlightedPortion() throws {
        let payload = try XCTUnwrap(MessageShare.payload(
            senderName: "Ada",
            senderEmail: "ada@example.com",
            subject: "Gate sensor",
            snippet: snippet,
            body: .shown(shown),
            choice: .selection("  No action needed. "),
            attachments: [MessageShare.AttachmentBytes(filename: "gate.jpg", contentType: "image/jpeg", data: Data([0xFF]))]
        ))
        XCTAssertTrue(payload.includesSelection)
        XCTAssertFalse(payload.includesShownBody)
        XCTAssertEqual(payload.items, [.text("No action needed.")])
        XCTAssertEqual(payload.imageCount, 0)
        XCTAssertEqual(payload.fileCount, 0)
        XCTAssertFalse(try XCTUnwrap(payload.text).contains("Subject:"))
        XCTAssertFalse(try XCTUnwrap(payload.text).contains("Ada"))
    }

    func testCardUsesTheSnippetEvenWhenTheBodyIsOpen() throws {
        let payload = try XCTUnwrap(MessageShare.payload(
            senderName: "Ada",
            senderEmail: "ada@example.com",
            subject: "Gate sensor",
            snippet: snippet,
            body: .shown(shown),
            choice: .visibleCard,
            attachments: [MessageShare.AttachmentBytes(filename: "gate.jpg", contentType: "image/jpeg", data: Data([0xFF]))]
        ))
        XCTAssertFalse(payload.includesShownBody)
        XCTAssertEqual(payload.imageCount, 0)
        let text = try XCTUnwrap(payload.text)
        XCTAssertTrue(text.contains("From: Ada <ada@example.com>"))
        XCTAssertTrue(text.contains(snippet))
        XCTAssertFalse(text.contains("No action needed."))
    }

    func testSealedBodyIsNotShared() {
        let sealed = "ciphertext-that-must-not-leave-the-phone"
        XCTAssertNil(MessageShare.payload(
            senderName: "Ada",
            senderEmail: "ada@example.com",
            subject: "Gate sensor",
            snippet: snippet,
            body: .notShown,
            choice: .fullMessage,
            attachments: [MessageShare.AttachmentBytes(filename: "gate.jpg", contentType: "image/jpeg", data: Data([0xFF]))]
        ))
        XCTAssertNil(MessageShare.payload(
            senderName: "Ada",
            senderEmail: "ada@example.com",
            subject: "Gate sensor",
            snippet: snippet,
            body: .notShown,
            choice: .selection(sealed)
        ))
        let card = MessageShare.payload(
            senderName: "Ada",
            senderEmail: "ada@example.com",
            subject: "Gate sensor",
            snippet: snippet,
            body: .notShown,
            choice: .visibleCard
        )
        XCTAssertEqual(card?.includesShownBody, false)
        XCTAssertFalse(card?.text?.contains(sealed) ?? true)
        XCTAssertEqual(MessageShare.choices(body: .notShown, selection: shown), [.visibleCard])
    }

    func testChoicesOfferSelectionOnlyInsideTheOpenBody() {
        XCTAssertEqual(
            MessageShare.choices(body: .shown(shown), selection: ""),
            [.fullMessage, .visibleCard]
        )
        XCTAssertEqual(
            MessageShare.choices(body: .shown(shown), selection: "   "),
            [.fullMessage, .visibleCard]
        )
        XCTAssertEqual(
            MessageShare.choices(body: .shown(shown), selection: "No action needed."),
            [.fullMessage, .selection("No action needed."), .visibleCard]
        )
        XCTAssertEqual(
            MessageShare.choices(body: .shown(shown), selection: "Subject: Gate sensor"),
            [.fullMessage, .visibleCard]
        )
        XCTAssertNil(MessageShare.highlightedPortion(in: shown, selection: "not in the message"))
    }

    func testEmptyOpenBodyFallsBackToTheSnippet() throws {
        let payload = try XCTUnwrap(MessageShare.payload(
            senderName: "",
            senderEmail: "ada@example.com",
            subject: "  ",
            snippet: snippet,
            body: .shown("  \n"),
            choice: .fullMessage
        ))
        XCTAssertFalse(payload.includesShownBody)
        XCTAssertEqual(payload.text, """
        From: ada@example.com
        Subject: (no subject)

        \(snippet)
        """)
    }

    func testAttachmentPayloadRefusesEmptyBytesAndKeepsImagesInMemory() throws {
        XCTAssertNil(MessageShare.attachmentPayload(filename: "gate.jpg", contentType: "image/jpeg", data: Data()))
        let jpeg = UITestFixtures.imageJPEG
        XCTAssertEqual([UInt8](jpeg.prefix(3)), [0xFF, 0xD8, 0xFF])
        XCTAssertEqual([UInt8](jpeg.suffix(2)), [0xFF, 0xD9])
        let image = try XCTUnwrap(MessageShare.attachmentPayload(filename: "gate.jpg", contentType: "image/jpeg", data: jpeg))
        XCTAssertEqual(image.imageCount, 1)
        XCTAssertEqual(image.fileCount, 0)
        XCTAssertEqual(MessageShare.delivery(of: try XCTUnwrap(image.items.first)), .memoryImage(jpeg, filename: "gate.jpg"))
        let notes = try XCTUnwrap(UITestFixtures.attachmentData(messageId: UITestFixtures.messageId, attachmentId: UITestFixtures.notesAttachmentId))
        XCTAssertEqual(String(decoding: notes, as: UTF8.self), "North gate notes.\n")
        let file = try XCTUnwrap(MessageShare.attachmentPayload(filename: "Gate notes.txt", contentType: "text/plain", data: notes))
        XCTAssertEqual(file.fileCount, 1)
        XCTAssertEqual(MessageShare.delivery(of: try XCTUnwrap(file.items.first)), .protectedTemporaryFile(notes, filename: "Gate notes.txt"))
        XCTAssertNil(UITestFixtures.attachmentData(messageId: "other", attachmentId: UITestFixtures.imageAttachmentId))
        XCTAssertNil(UITestFixtures.attachmentData(messageId: UITestFixtures.messageId, attachmentId: "missing"))
    }

    func testShareLabelsAndIdentifiersStayStable() {
        XCTAssertEqual(MessageShare.title, "Share")
        XCTAssertEqual(MessageShare.title(.fullMessage, verbose: false), "Full message")
        XCTAssertEqual(MessageShare.title(.selection("x"), verbose: false), "Selected text")
        XCTAssertEqual(MessageShare.title(.visibleCard, verbose: false), "Subject and sender")
        XCTAssertEqual(MessageShare.title(.fullMessage, verbose: true), "Share full message")
        XCTAssertEqual(MessageShare.title(.selection("x"), verbose: true), "Share selected text")
        XCTAssertEqual(MessageShare.title(.visibleCard, verbose: true), "Share subject and sender")
        XCTAssertEqual(MessageShare.toolbarIdentifier, "mail.share.toolbar")
        XCTAssertEqual(MessageShare.listIdentifier, "mail.share.list")
        XCTAssertEqual(MessageShare.sheetIdentifier, "mail.share.sheet")
        XCTAssertEqual(MessageShare.identifier(.fullMessage, inContextMenu: false), "mail.share.full")
        XCTAssertEqual(MessageShare.identifier(.selection("x"), inContextMenu: false), "mail.share.selection")
        XCTAssertEqual(MessageShare.identifier(.visibleCard, inContextMenu: false), "mail.share.card")
        XCTAssertEqual(MessageShare.identifier(.fullMessage, inContextMenu: true), "mail.share.context.full")
        XCTAssertEqual(MessageShare.bodyIdentifier("msg_uitest_gate"), "mail.message.body.msg_uitest_gate")
        XCTAssertEqual(MessageShare.attachmentIdentifier("att_uitest"), "mail.share.attachment.att_uitest")
        XCTAssertEqual(MessageShare.attachmentMenuIdentifier("att_uitest_notes"), "mail.share.attachment.menu.att_uitest_notes")
        XCTAssertFalse(MessageShare.isRasterImage("image/svg+xml"))
        XCTAssertTrue(MessageShare.isRasterImage("image/png"))
        XCTAssertFalse(MessageShare.isRasterImage("application/pdf"))
    }

    func testShareControlsAreWiredAndDoNotLogOrWriteTheMessage() throws {
        let core = try String(contentsOf: iosFile("App/Sources/LojoMailCore/MessageShare.swift"), encoding: .utf8)
        XCTAssertFalse(core.contains("FileManager"))
        XCTAssertFalse(core.contains("print("))
        XCTAssertFalse(core.contains("Logger("))
        XCTAssertFalse(core.contains("os_log"))
        let sheet = try String(contentsOf: iosFile("App/Sources/LojoMail/Design/ShareSheet.swift"), encoding: .utf8)
        XCTAssertTrue(sheet.contains("case .memoryText"))
        XCTAssertTrue(sheet.contains("case .memoryImage"))
        XCTAssertTrue(sheet.contains("case .protectedTemporaryFile"))
        XCTAssertTrue(sheet.contains("popover.sourceView"))
        XCTAssertTrue(sheet.contains("MessageShare.sheetIdentifier"))
        XCTAssertFalse(sheet.contains("print("))
        XCTAssertFalse(sheet.contains("Logger("))
        let mailbox = try String(contentsOf: iosFile("App/Sources/LojoMail/Views/MailboxView.swift"), encoding: .utf8)
        XCTAssertTrue(mailbox.contains("MessageShare.listIdentifier"))
        XCTAssertTrue(mailbox.contains("accessibilityAction(named: Text(MessageShare.title))"))
        XCTAssertTrue(mailbox.contains("startListShare"))
        let searchResults = functionBody(mailbox, "searchResults")
        XCTAssertTrue(searchResults.contains("daySections"), "Search rows must use the same cards as the inbox")
        let card = functionBody(mailbox, "conversationCard")
        XCTAssertTrue(card.contains("startListShare"))
        XCTAssertTrue(card.contains("contextActions"))
        XCTAssertTrue(functionBody(mailbox, "contextActions").contains("leadingActions"))
        XCTAssertTrue(functionBody(mailbox, "leadingActions").contains("listShareButton"))
        let thread = try String(contentsOf: iosFile("App/Sources/LojoMail/Views/ThreadView.swift"), encoding: .utf8)
        XCTAssertTrue(thread.contains("MessageShare.toolbarIdentifier"))
        XCTAssertTrue(thread.contains("MessageShare.attachmentIdentifier"))
        XCTAssertTrue(thread.contains("MessageShare.attachmentMenuIdentifier"))
        XCTAssertTrue(thread.contains("commitShare"))
        let model = try String(contentsOf: iosFile("App/Sources/LojoMail/Model/AppModel.swift"), encoding: .utf8)
        XCTAssertTrue(model.contains("func shareBodySource"))
        XCTAssertTrue(model.contains(".notShown"))
        XCTAssertFalse(model.contains("print("))
    }

    private func functionBody(_ source: String, _ name: String) -> String {
        guard let start = source.range(of: "func \(name)") else { return "" }
        let after = source[start.upperBound...]
        guard let open = after.range(of: "{") else { return "" }
        var depth = 0
        var index = open.lowerBound
        while index < after.endIndex {
            let character = after[index]
            if character == "{" { depth += 1 }
            if character == "}" {
                depth -= 1
                if depth == 0 { return String(after[open.lowerBound...index]) }
            }
            index = after.index(after: index)
        }
        return String(after[open.lowerBound...])
    }

    private func iosFile(_ relative: String) -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent(relative)
    }
}
