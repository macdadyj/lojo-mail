import XCTest
@testable import LojoMailCore

final class SiUITests: XCTestCase {
    func testFilterScreenApplyAllAndOneRow() {
        var screen = SiFilterScreen(result: SiFilterResult(killSwitch: false, proposals: [
            proposal("m1", actions: [SiAction(type: "label", labels: ["receipts"])], saveRule: false),
            proposal("m2", actions: [SiAction(type: "trash")], saveRule: true),
            proposal("m3", actions: [], saveRule: false),
        ]))
        XCTAssertEqual(Set(screen.applyAll.map(\.messageId)), ["m1", "m2"])
        XCTAssertTrue(screen.canApply)
        XCTAssertEqual(screen.applyOne("m2").map(\.messageId), ["m2"])
        XCTAssertTrue(screen.applyOne("m3").isEmpty)
        screen.toggle("m1")
        XCTAssertEqual(screen.applyAll.map(\.messageId), ["m2"])
        screen.setSaveRule("m1", true)
        XCTAssertEqual(screen.proposals.first { $0.messageId == "m1" }?.saveRule, true)
    }

    func testKillSwitchBlocksApply() {
        let screen = SiFilterScreen(result: SiFilterResult(killSwitch: true, proposals: [
            proposal("m1", actions: [SiAction(type: "spam")], saveRule: false),
        ]))
        XCTAssertFalse(screen.canApply)
        XCTAssertTrue(screen.applyAll.isEmpty)
        XCTAssertTrue(screen.applyOne("m1").isEmpty)
    }

    func testHardDeleteIsNotApplied() {
        let row = proposal("m1", actions: [SiAction(type: "delete"), SiAction(type: "trash")], saveRule: false)
        XCTAssertEqual(row.forApply.actions.map(\.type), ["trash"])
        let screen = SiFilterScreen(result: SiFilterResult(killSwitch: false, proposals: [
            proposal("gone", actions: [SiAction(type: "hardDelete")], saveRule: false),
        ]))
        XCTAssertTrue(screen.applyAll.isEmpty)
        XCTAssertFalse(screen.canApply)
    }

    func testReplyScreenNeverSendsAndOpensCompose() {
        var screen = SiReplyScreen(tone: .brief, instruction: "say yes, propose Tuesday")
        XCTAssertFalse(screen.sendsAutomatically)
        XCTAssertTrue(screen.opensInCompose)
        XCTAssertTrue(screen.canGenerate)
        XCTAssertEqual(SiTone.allCases.map(\.title), ["Friendly", "Brief", "Formal", "Warm", "Direct"])
        screen.instruction = String(repeating: "a", count: 501)
        XCTAssertFalse(screen.canGenerate)
    }

    func testActionSummariesAndLabelFolders() {
        XCTAssertEqual(SiAction(type: "trash").summary(from: "a@b.example", domain: "b.example"), "Move to Trash")
        XCTAssertEqual(SiAction(type: "blockSender").summary(from: "news@northwind.example", domain: "northwind.example"), "Block news@northwind.example")
        XCTAssertEqual(SiAction(type: "blockDomain").summary(from: "a@b.example", domain: "b.example"), "Block @b.example")
        XCTAssertEqual(SiAction(type: "label", labels: ["church", "family"]).summary(from: "", domain: ""), "Label Church, Family")
        XCTAssertEqual(SiLabels.suggested, ["receipts", "newsletters", "church", "family", "work"])
        XCTAssertEqual(SiLabels.title("work"), "Work")
    }

    func testToolbarFilterWithMoreThanTwentyFiveMessagesSendsAtMostTwentyFiveIds() throws {
        let messages = try (0..<40).map { index in try sampleMessage(index) }
        let texts = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, "body \($0.id)") })
        let sent = SiToolbarFilter.request(messages: messages, texts: texts)
        let reversed = SiToolbarFilter.request(messages: Array(messages.reversed()), texts: texts)
        XCTAssertEqual(sent.messageIds, reversed.messageIds)
        XCTAssertLessThanOrEqual(sent.messageIds.count, SiToolbarFilter.limit)
        XCTAssertEqual(sent.messageIds.count, 25)
        XCTAssertEqual(sent.messageIds, (15...39).reversed().map { String(format: "m%02d", $0) })
        XCTAssertEqual(sent.texts.count, 25)
        XCTAssertEqual(Set(sent.texts.keys), Set(sent.messageIds))
        XCTAssertFalse(sent.messageIds.contains("m00"))
        XCTAssertFalse(sent.texts.keys.contains("m14"))
        XCTAssertTrue(sent.truncated)
        XCTAssertEqual(sent.note, "SI looked at the newest 25.")
        XCTAssertEqual(sent.note, SiToolbarFilter.lookedAtNote)

        let selectedMessages = try (0..<30).map { index in try sampleMessage(index) }
        let selected = SiToolbarFilter.request(messages: selectedMessages, texts: texts)
        XCTAssertEqual(selected.messageIds.count, 25)
        XCTAssertEqual(selected.messageIds.first, "m29")
        XCTAssertEqual(selected.messageIds.last, "m05")
        XCTAssertEqual(selected.texts.count, 25)
        XCTAssertEqual(selected.note, SiToolbarFilter.lookedAtNote)

        let few = SiToolbarFilter.request(messages: Array(messages.prefix(4)), texts: texts)
        XCTAssertEqual(few.messageIds.count, 4)
        XCTAssertEqual(few.texts.count, 4)
        XCTAssertFalse(few.truncated)
        XCTAssertNil(few.note)

        let view = try String(contentsOf: mailboxView(), encoding: .utf8)
        XCTAssertTrue(view.contains("SiToolbarFilter.request"))
        XCTAssertTrue(view.contains("openFilter(selectedOnly:"))
        XCTAssertTrue(view.contains("accessibilityIdentifier(\"si.filter\")"))
        XCTAssertTrue(view.contains("capped: payload.truncated"))
        let filterButton = view.range(of: "private var filterButton")
        let moreMenu = view.range(of: "private var moreMenu")
        if let filterButton, let moreMenu {
            XCTAssertLessThan(filterButton.lowerBound, moreMenu.lowerBound)
            let between = view[filterButton.lowerBound..<moreMenu.lowerBound]
            XCTAssertTrue(between.contains("SiEntry.icon"))
            XCTAssertTrue(between.contains("openFilter(selectedOnly: selecting && !selectedThreads.isEmpty)"))
        } else {
            XCTFail("toolbar Filter with SI button is missing")
        }
    }

    func testDecodesAFilterResultAndABlock() throws {
        let filter = try JSONDecoder().decode(SiFilterResult.self, from: Data(#"""
        {"killSwitch":false,"proposals":[{"messageId":"m","from":"news@northwind.example","domain":"northwind.example","subject":"Notes","reason":"Newsletter","actions":[{"type":"label","labels":["newsletters"]}],"saveRule":true}]}
        """#.utf8))
        XCTAssertEqual(filter.proposals.first?.actions.first?.labels, ["newsletters"])
        XCTAssertTrue(filter.proposals.first?.saveRule ?? false)
        XCTAssertNil(filter.truncated)
        XCTAssertNil(filter.total)
        XCTAssertFalse(SiFilterScreen(result: filter).truncated)
        let capped = try JSONDecoder().decode(SiFilterResult.self, from: Data(#"""
        {"killSwitch":false,"truncated":true,"total":40,"proposals":[]}
        """#.utf8))
        XCTAssertEqual(capped.truncated, true)
        XCTAssertEqual(capped.total, 40)
        XCTAssertTrue(SiFilterScreen(result: capped).truncated)
        let page = try JSONDecoder().decode(SiBlockedPage.self, from: Data(#"""
        {"blocked":[{"ruleId":"si-block-sender-news","kind":"sender","value":"news@northwind.example","name":"SI block"}],"changeId":"sic_1"}
        """#.utf8))
        XCTAssertEqual(page.blocked.first?.title, "news@northwind.example")
        XCTAssertEqual(page.changeId, "sic_1")
        let rules = try JSONDecoder().decode(RulesDocument.self, from: Data(#"{"paused":false,"killSwitch":false,"siKillSwitch":true,"rules":[]}"#.utf8))
        XCTAssertEqual(rules.siKillSwitch, true)
    }

    func testActionBarKeepsSiBesideReply() {
        XCTAssertEqual(SiEntry.actionBar, ["Reply", "Reply All", "Reply with SI", "Reply All with SI", "Filter with SI"])
        XCTAssertEqual(SiEntry.icon, "sparkles")
        XCTAssertFalse(AppChrome.tabs.contains("Review"))
        XCTAssertEqual(SiDirectChoice.allCases.map(\.title), [
            "Filter to Spam", "Filter to Label…", "Block sender", "Move to Trash", "Let SI decide",
        ])
        XCTAssertFalse(SiDirectChoice.decide.appliesOnTap)
        XCTAssertTrue(SiDirectChoice.trash.appliesOnTap)
    }

    func testDirectChoicesStayInTrashAndHonorTheKillSwitch() {
        var sheet = SiMessageFilter(
            messageIds: ["m1", "m2"],
            from: "News@Northwind.example",
            domain: "Northwind.example",
            subject: "Notes",
            existingLabels: ["family", "flagged", "Church"]
        )
        XCTAssertEqual(sheet.from, "news@northwind.example")
        XCTAssertEqual(sheet.proposals(for: .spam).map(\.actions.first?.type), ["spam", "spam"])
        XCTAssertEqual(sheet.proposals(for: .spam).map(\.saveRule), [false, false])
        sheet.saveForFuture = true
        XCTAssertEqual(sheet.proposals(for: .trash).first?.actions.map(\.type), ["trash"])
        XCTAssertEqual(sheet.proposals(for: .trash).first?.saveRule, true)
        XCTAssertEqual(sheet.proposals(for: .blockSender).first?.actions.map(\.type), ["blockSender"])
        XCTAssertTrue(sheet.proposals(for: .decide).isEmpty)
        let types = SiDirectChoice.allCases.flatMap { choice in
            sheet.proposals(for: choice).flatMap { proposal in proposal.actions.map { $0.type } }
        }
        XCTAssertFalse(types.contains("delete") || types.contains("hardDelete") || types.contains("purge"))
        sheet.killSwitch = true
        XCTAssertTrue(SiDirectChoice.allCases.allSatisfy { sheet.proposals(for: $0).isEmpty })
    }

    func testLabelChipsUseTheSuggestionAndRejectABadName() {
        var sheet = SiMessageFilter(messageIds: ["m1"], from: "a@b.example", domain: "b.example", subject: "Receipt", existingLabels: ["family", "flagged", "Church"])
        sheet.useSuggestion("Receipts")
        XCTAssertEqual(sheet.labelChips, ["receipts", "family", "church"])
        XCTAssertTrue(sheet.isSuggested("receipts"))
        XCTAssertEqual(sheet.proposals(for: .label).first?.actions.first?.labels, ["receipts"])
        sheet.makingNewLabel = true
        sheet.customLabel = "  Church Group "
        XCTAssertEqual(sheet.proposals(for: .label).first?.actions.first?.labels, ["church group"])
        sheet.customLabel = "flagged"
        XCTAssertTrue(sheet.proposals(for: .label).isEmpty)
        sheet.customLabel = ""
        XCTAssertTrue(sheet.proposals(for: .label).isEmpty)
        sheet.saveForFuture = false
        XCTAssertTrue(sheet.proposals(for: .blockSender).isEmpty)
    }

    func testSiRulesAreRecognized() {
        var rule = Rule(id: "si-file-news", name: "SI file", enabled: true, actions: [], stop: nil, createdBy: nil, updatedAt: nil)
        XCTAssertTrue(rule.isSiRule)
        XCTAssertFalse(rule.isSiBlock)
        rule.id = "si-block-sender-news"
        XCTAssertTrue(rule.isSiBlock)
        rule.id = "keep"
        XCTAssertFalse(rule.isSiRule)
    }

    private func proposal(_ id: String, actions: [SiAction], saveRule: Bool) -> SiProposal {
        SiProposal(messageId: id, from: "news@northwind.example", domain: "northwind.example", subject: "Notes", reason: "Newsletter", actions: actions, saveRule: saveRule)
    }

    private func sampleMessage(_ index: Int) throws -> Message {
        let minute = String(format: "%02d", index)
        let id = String(format: "m%02d", index)
        let json = """
        {"id":"\(id)","threadId":"t\(index)","folder":"inbox","origin":"inbound","from":{"email":"a@example.com"},"to":[],"subject":"S \(index)","date":"2026-12-01T12:\(minute):00Z","unread":true,"labels":[],"attachments":[],"locked":false,"text":"body \(id)"}
        """
        return try JSONDecoder().decode(Message.self, from: Data(json.utf8))
    }

    private func mailboxView() -> URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("App/Sources/LojoMail/Views/MailboxView.swift")
    }
}
