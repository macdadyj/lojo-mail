import Foundation

/// In-memory mailbox for UI tests. Never written to the Keychain and never enables test mode.
public enum UITestFixtures {
    public static let mailbox = "lojo@cyberphysical.us"
    public static let enablesTestMode = false
    public static let writesEnvelopeKey = false
    public static let deletesEnvelopeKey = false
    public static let persistsSession = false

    public static let threadId = "thr_uitest_gate"
    public static let messageId = "msg_uitest_gate"
    public static let imageAttachmentId = "att_uitest"
    public static let notesAttachmentId = "att_uitest_notes"
    public static let draftId = "drf_uitest_queue"
    public static let assistantDraftId = "drf_uitest_added"
    public static let sentDraftId = "drf_uitest_sent"
    public static let htmlThreadId = "thr_uitest_html"
    public static let htmlMessageId = "msg_uitest_html"
    public static let largeBodyThreadId = "thr_uitest_large_body"
    public static let largeBodyMessageId = "msg_uitest_large_body"
    public static let largeBodyMarker = "LARGEBODY-RENDER-OK"
    public static let nextdoorPlainVerifiedId = "msg_uitest_nextdoor_plain_verified"
    public static let nextdoorPlainUnverifiedId = "msg_uitest_nextdoor_plain_unverified"
    public static let nextdoorHTMLVerifiedId = "msg_uitest_nextdoor_html_verified"
    public static let nextdoorHTMLUnverifiedId = "msg_uitest_nextdoor_html_unverified"
    public static let nextdoorPlainVerifiedThread = "thr_uitest_nextdoor_plain_verified"
    public static let nextdoorPlainUnverifiedThread = "thr_uitest_nextdoor_plain_unverified"
    public static let nextdoorHTMLVerifiedThread = "thr_uitest_nextdoor_html_verified"
    public static let nextdoorHTMLUnverifiedThread = "thr_uitest_nextdoor_html_unverified"

    public static func session() -> Session {
        Session(sessionToken: "hs_uitest.fixture", expiresAt: "2099-01-01T00:00:00.000Z")
    }

    public static func settings() throws -> ServerSettings {
        try decode("""
        {"mailbox":"lojo@cyberphysical.us","domain":"cyberphysical.us","llmProvider":"grok","dailyTokenBudget":200000,"budgetUsed":1200,"unlocked":true,"envelopeKeyFingerprint":"aaaa-bbbb-cccc-dddd","draftAttachments":{"maxMessageBytes":4000000,"maxFiles":10},"dev":false,"principal":"human"}
        """)
    }

    public static func inbox() throws -> [Message] {
        var messages = try decodeMessages("""
        [
          {"id":"msg_uitest_gate","threadId":"thr_uitest_gate","folder":"inbox","origin":"inbound","from":{"email":"ada@example.com","name":"Ada"},"to":[{"email":"lojo@cyberphysical.us"},{"email":"bea@example.com"}],"cc":[{"email":"ada@example.com"},{"email":"copy@example.com"}],"subject":"Gate sensor","date":"2026-10-15T14:05:00.000Z","snippet":"The north gate is back online.","unread":true,"labels":[],"attachments":[{"id":"att_uitest","filename":"gate.jpg","contentType":"image/jpeg","size":24000},{"id":"att_uitest_notes","filename":"Gate notes.txt","contentType":"text/plain","size":17}],"bulk":false,"pgpEncrypted":false,"ai":{"priority":"later","phishingScore":0},"locked":false,"text":"The north gate is back online. No action needed.","verdicts":{"dmarc":"pass","spf":"pass","dkim":"pass"}},
          {"id":"msg_uitest_gate_camera","threadId":"thr_uitest_gate_camera","folder":"inbox","origin":"inbound","from":{"email":"ada@example.com","name":"Ada"},"to":[{"email":"lojo@cyberphysical.us"}],"subject":"South gate camera","date":"2026-10-15T11:00:00.000Z","snippet":"The south camera is recording.","unread":false,"labels":[],"attachments":[],"locked":false,"text":"The south camera is recording."},
          {"id":"msg_uitest_news","threadId":"thr_uitest_news","folder":"inbox","origin":"inbound","from":{"email":"news@northwind.example","name":"Northwind"},"to":[{"email":"lojo@cyberphysical.us"}],"subject":"Weekly notes","date":"2026-10-14T09:00:00.000Z","snippet":"This week's newsletter.","unread":false,"labels":[],"attachments":[],"locked":false,"text":"This week's newsletter from Northwind."}
        ]
        """)
        messages.append(htmlMessage())
        messages.append(largeBodyMessage())
        messages.append(contentsOf: nextdoorMessages())
        messages.append(contentsOf: readabilityMessages())
        return messages
    }

    /// The Dec 2026 Nextdoor report: text/plain, HTML, and multipart, for a verified and an unverified sender.
    private static func nextdoorMessages() -> [Message] {
        [
            nextdoorMessage(
                id: nextdoorPlainVerifiedId,
                threadId: nextdoorPlainVerifiedThread,
                date: "2026-10-02T12:00:00.000Z",
                verified: true,
                text: NextdoorNotice.plainText,
                html: nil
            ),
            nextdoorMessage(
                id: nextdoorPlainUnverifiedId,
                threadId: nextdoorPlainUnverifiedThread,
                date: "2026-10-01T12:00:00.000Z",
                verified: false,
                text: NextdoorNotice.plainText,
                html: nil
            ),
            nextdoorMessage(
                id: nextdoorHTMLVerifiedId,
                threadId: nextdoorHTMLVerifiedThread,
                date: "2026-09-30T12:00:00.000Z",
                verified: true,
                text: NextdoorNotice.plainText,
                html: NextdoorNotice.html
            ),
            nextdoorMessage(
                id: nextdoorHTMLUnverifiedId,
                threadId: nextdoorHTMLUnverifiedThread,
                date: "2026-09-29T12:00:00.000Z",
                verified: false,
                text: nil,
                html: NextdoorNotice.html
            ),
        ]
    }

    private static func nextdoorMessage(id: String, threadId: String, date: String, verified: Bool, text: String?, html: String?) -> Message {
        Message(
            id: id,
            threadId: threadId,
            folder: "inbox",
            origin: "inbound",
            from: Address(name: NextdoorNotice.senderName, email: NextdoorNotice.senderEmail),
            to: [Address(email: mailbox)],
            subject: NextdoorNotice.subject,
            date: date,
            snippet: "Jane Doe posted near you on Nextdoor.",
            unread: false,
            labels: [NextdoorNotice.junkLabel],
            bulk: true,
            verdicts: Verdicts(spam: "PASS", virus: "PASS", spf: "pass", dkim: "pass", dmarc: verified ? "pass" : "fail"),
            locked: false,
            text: text,
            html: html,
            attachments: []
        )
    }

    public static let wideThreadId = "thr_uitest_html_wide"
    public static let wideMessageId = "msg_uitest_html_wide"
    public static let darkThreadId = "thr_uitest_html_dark"
    public static let darkMessageId = "msg_uitest_html_dark"
    public static let lightThreadId = "thr_uitest_html_light"
    public static let lightMessageId = "msg_uitest_html_light"
    public static let colorlessThreadId = "thr_uitest_html_colorless"
    public static let colorlessMessageId = "msg_uitest_html_colorless"
    public static let inkThreadId = "thr_uitest_html_ink"
    public static let inkMessageId = "msg_uitest_html_ink"
    public static let groundThreadId = "thr_uitest_html_ground"
    public static let groundMessageId = "msg_uitest_html_ground"
    public static let plainThreadId = "thr_uitest_plain"
    public static let plainMessageId = "msg_uitest_plain"
    public static let badgeAttachmentId = "att_uitest_badge"

    /// Synthetic HTML and one plain note. Dates sit under the October fixtures so Ada's group stays together.
    private static func readabilityMessages() -> [Message] {
        [
            readable(
                id: wideMessageId,
                threadId: wideThreadId,
                from: "Harbor Market",
                email: "market@harbor.example",
                subject: "Harbor market this week",
                date: "2026-09-20T15:00:00.000Z",
                text: "Harbor stalls open at eight. Lighthouse tours leave at four.",
                html: HTMLMailFixtures.wideNewsletter,
                attachments: [
                    AttachmentMeta(
                        id: badgeAttachmentId,
                        filename: "badge.png",
                        contentType: "image/png",
                        size: HTMLMailFixtures.badgePNG.count,
                        contentId: HTMLMailFixtures.cidContentId
                    ),
                ]
            ),
            readable(
                id: darkMessageId,
                threadId: darkThreadId,
                from: "Night Market",
                email: "night@market.example",
                subject: "Night market",
                date: "2026-09-19T15:00:00.000Z",
                text: "The stall lights stay warm against the dark page.",
                html: HTMLMailFixtures.darkPalette
            ),
            readable(
                id: lightMessageId,
                threadId: lightThreadId,
                from: "Morning Market",
                email: "morning@market.example",
                subject: "Morning market",
                date: "2026-09-18T15:00:00.000Z",
                text: "The bread is on the front table and the awning is white.",
                html: HTMLMailFixtures.lightPalette
            ),
            readable(
                id: colorlessMessageId,
                threadId: colorlessThreadId,
                from: "Plain Note",
                email: "note@market.example",
                subject: "A note with no colors",
                date: "2026-09-17T15:00:00.000Z",
                text: "A note with no colors of its own, just the words.",
                html: HTMLMailFixtures.colorless
            ),
            readable(
                id: inkMessageId,
                threadId: inkThreadId,
                from: "Ink Only",
                email: "ink@market.example",
                subject: "Ink without a background",
                date: "2026-09-16T15:00:00.000Z",
                text: "This note names a text color and no background.",
                html: HTMLMailFixtures.textWithoutBackground
            ),
            readable(
                id: groundMessageId,
                threadId: groundThreadId,
                from: "Ground Only",
                email: "ground@market.example",
                subject: "A dark background",
                date: "2026-09-15T15:00:00.000Z",
                text: "This note names a dark background and no text color.",
                html: HTMLMailFixtures.backgroundWithoutText
            ),
            readable(
                id: plainMessageId,
                threadId: plainThreadId,
                from: "Plain Words",
                email: "words@market.example",
                subject: "Plain text note",
                date: "2026-09-14T15:00:00.000Z",
                text: HTMLMailFixtures.plainText,
                html: nil
            ),
        ]
    }

    private static func readable(
        id: String,
        threadId: String,
        from: String,
        email: String,
        subject: String,
        date: String,
        text: String,
        html: String?,
        attachments: [AttachmentMeta] = []
    ) -> Message {
        Message(
            id: id,
            threadId: threadId,
            folder: "inbox",
            origin: "inbound",
            from: Address(name: from, email: email),
            to: [Address(email: mailbox)],
            subject: subject,
            date: date,
            snippet: text,
            unread: false,
            labels: [],
            bulk: false,
            verdicts: Verdicts(spf: "pass", dkim: "pass", dmarc: "pass"),
            locked: false,
            text: text,
            html: html,
            attachments: attachments
        )
    }

    /// Promotional HTML in the text and html parts, the shape of the Dec 2026 report.
    /// A long plain body, the same shape as a message whose sealed envelope is too big for Lambda to return inline.
    private static func largeBodyMessage() -> Message {
        Message(
            id: largeBodyMessageId,
            threadId: largeBodyThreadId,
            folder: "inbox",
            origin: "inbound",
            from: Address(name: "Gallery", email: "scan@gallery.example"),
            to: [Address(email: mailbox)],
            subject: "Gallery scan",
            date: "2026-09-18T09:00:00.000Z",
            snippet: largeBodyMarker,
            unread: false,
            labels: [],
            bulk: false,
            verdicts: Verdicts(spam: "PASS", virus: "PASS", spf: "pass", dkim: "pass", dmarc: "pass"),
            locked: false,
            text: largeBodyMarker,
            attachments: []
        )
    }

    private static func largeBodyText() -> String {
        let paragraph = "The gallery scan continues with another strip of the mural. "
        return largeBodyMarker + "\n" + String(repeating: paragraph, count: 400)
    }

    private static func htmlMessage() -> Message {
        Message(
            id: htmlMessageId,
            threadId: htmlThreadId,
            folder: "inbox",
            origin: "inbound",
            from: Address(name: "Roman Catholic Gear", email: "gearup@romancatholicgear.com"),
            to: [Address(email: "lojo@cyberphysical.us")],
            subject: "Now live: The Holy Family Combat Rosary",
            date: "2026-12-05T18:00:00.000Z",
            snippet: "Now live: The Holy Family Combat Rosary",
            unread: false,
            labels: ["church"],
            bulk: true,
            verdicts: Verdicts(spam: "PASS", virus: "PASS", spf: "pass", dkim: "pass", dmarc: "pass"),
            locked: true,
            text: HTMLBody.gearPromoFixture,
            html: HTMLBody.gearPromoFixture,
            attachments: []
        )
    }

    public static func sent() throws -> [Message] {
        try decodeMessages("""
        [
          {"id":"msg_uitest_sent","threadId":"thr_uitest_sent","folder":"sent","origin":"sent","from":{"email":"lojo@cyberphysical.us"},"to":[{"email":"lojo-test@cyberphysical.us"}],"subject":"Re: Gate sensor","date":"2026-10-13T18:00:00.000Z","snippet":"Thanks — I see it.","unread":false,"labels":[],"attachments":[],"locked":false,"text":"Thanks — I see it."}
        ]
        """)
    }

    public static func trash() throws -> [Message] {
        try decodeMessages("""
        [
          {"id":"msg_uitest_trash","threadId":"thr_uitest_trash","folder":"trash","origin":"inbound","from":{"email":"bulk@example.com"},"to":[{"email":"lojo@cyberphysical.us"}],"subject":"Old flyer","date":"2026-10-10T12:00:00.000Z","snippet":"You can restore this.","unread":false,"labels":[],"attachments":[],"locked":false,"text":"You can restore this.","trashedBy":"human","keepUntil":"2026-11-09T12:00:00.000Z"}
        ]
        """)
    }

    public static func thread(_ id: String) throws -> [Message] {
        let matches = try ThreadOpen.listed(id, in: inbox() + sent() + trash())
        if matches.isEmpty { throw ThreadOpenError.notFound(id) }
        return matches
    }

    public static func drafts() throws -> [DraftView] {
        [
            try decode("""
            {"draft":{"id":"drf_uitest_queue","to":[{"email":"ada@example.com"}],"cc":[],"subject":"Re: Gate sensor","status":"pending_approval","origin":"ai","lastEditedBy":"ai","aiGenerated":true,"pgp":"auto","createdAt":"2026-10-15T14:20:00.000Z","updatedAt":"2026-10-15T14:20:00.000Z"},"text":"Thanks Ada — I see the gate is back online."}
            """),
            try decode("""
            {"draft":{"id":"drf_uitest_sent","to":[{"email":"lojo-test@cyberphysical.us"}],"cc":[],"subject":"Sent earlier","status":"sent","origin":"human","pgp":"auto","createdAt":"2026-10-13T18:00:00.000Z","updatedAt":"2026-10-13T18:00:00.000Z","sentMessageId":"msg_uitest_sent"},"text":"Thanks — I see it."}
            """),
            try decode("""
            {"draft":{"id":"drf_uitest_added","to":[{"email":"ada@example.com","origin":"thread"}],"cc":[{"email":"quoted-spy@outside.example","origin":"assistant"}],"bcc":[{"email":"blind-spy@outside.example","origin":"assistant"}],"subject":"Re: Gate sensor","status":"suggested","origin":"ai","aiGenerated":true,"pgp":"auto","createdAt":"2026-10-15T14:30:00.000Z","updatedAt":"2026-10-15T14:30:00.000Z"},"text":"Thanks Ada.","assistantAddedRecipients":["quoted-spy@outside.example","blind-spy@outside.example"]}
            """),
        ]
    }

    public static func rules() throws -> RulesState {
        try decode("""
        {"rules":{"version":1,"paused":false,"killSwitch":false,"sendKillSwitch":false,"siKillSwitch":false,"trashRetentionDays":30,"maxAutoSendPerDay":20,"rules":[{"id":"r_ack","name":"Ack known senders","enabled":true,"match":{"from":["@example.com"]},"actions":[{"type":"reply","reply":{"mode":"draft","template":"Thanks","maxChars":400}},{"type":"label","labels":["ack"]}],"stop":false,"createdBy":"human","updatedAt":"2026-10-01T00:00:00Z"}],"updatedAt":"2026-10-15T00:00:00.000Z","updatedBy":"human"},"autoSendEnabled":false}
        """)
    }

    public static func filterResult() -> SiFilterResult {
        SiFilterResult(killSwitch: false, proposals: [
            SiProposal(
                messageId: messageId,
                from: "news@northwind.example",
                domain: "northwind.example",
                subject: "Weekly notes",
                reason: "Looks like a newsletter.",
                actions: [SiAction(type: "label", labels: ["newsletters"])],
                saveRule: false
            ),
        ])
    }

    public static func blocked() -> [SiBlock] {
        [
            SiBlock(ruleId: "si-block-sender-news", kind: "sender", value: "ads@example.com", name: "SI block"),
        ]
    }

    /// Bytes the UI-test mailbox returns from `attachmentData`. Same in-memory path as message text: nothing is fetched and nothing is written ahead of the share sheet.
    public static func attachmentData(messageId: String, attachmentId: String) -> Data? {
        if messageId == wideMessageId, attachmentId == badgeAttachmentId {
            return HTMLMailFixtures.badgePNG
        }
        guard messageId == Self.messageId else { return nil }
        switch attachmentId {
        case imageAttachmentId:
            return imageJPEG
        case notesAttachmentId:
            return Data("North gate notes.\n".utf8)
        default:
            return nil
        }
    }

    /// A 1×1 JPEG. The inbox row still shows the fixture's declared size; these are the bytes the share sheet receives.
    public static let imageJPEG: Data = {
        let base64 = "/9j/4AAQSkZJRgABAQAAAQABAAD/2wCEAAkGBxISEhUSEhIVFRUVFRUVFRUVFRUVFRUWFxUVFRUYHSggGBolGxUVITEhJSkrLi4uFx8zODMtNygtLisBCgoKDg0OGhAQGy0lHyUtLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLS0tLf/AABEIAQAAgAMBIgACEQEDEQH/xAAbAAABBQEBAAAAAAAAAAAAAAADAAIEBQYBB//EABQBAQAAAAAAAAAAAAAAAAAAAAD/xAAUAQEAAAAAAAAAAAAAAAAAAAAA/8QAFBEBAAAAAAAAAAAAAAAAAAAAAP/aAAwDAQACEQMRAD8A7gD/2Q=="
        return Data(base64Encoded: base64) ?? Data()
    }()

    public static func body(for message: Message) -> SealedBody {
        if message.threadId.hasPrefix("thr_uitest_nextdoor") {
            return SealedBody(text: message.text ?? "", html: message.html)
        }
        if message.id == largeBodyMessageId {
            return SealedBody(text: largeBodyText(), html: nil)
        }
        switch message.id {
        case wideMessageId:
            return SealedBody(text: message.text ?? "", html: HTMLMailFixtures.wideNewsletter)
        case darkMessageId:
            return SealedBody(text: message.text ?? "", html: HTMLMailFixtures.darkPalette)
        case lightMessageId:
            return SealedBody(text: message.text ?? "", html: HTMLMailFixtures.lightPalette)
        case colorlessMessageId:
            return SealedBody(text: message.text ?? "", html: HTMLMailFixtures.colorless)
        case inkMessageId:
            return SealedBody(text: message.text ?? "", html: HTMLMailFixtures.textWithoutBackground)
        case groundMessageId:
            return SealedBody(text: message.text ?? "", html: HTMLMailFixtures.backgroundWithoutText)
        case plainMessageId:
            return SealedBody(text: HTMLMailFixtures.plainText, html: nil)
        default:
            break
        }
        if message.id == htmlMessageId {
            return SealedBody(
                text: HTMLBody.gearPromoFixture,
                html: HTMLBody.gearPromoFixture,
                ai: SealedBody.AI(
                    summary: "The Holy Family Combat Rosary is now live.",
                    threadSummary: "Roman Catholic Gear announced the Holy Family Combat Rosary.",
                    actionItems: [],
                    phishingReasons: []
                )
            )
        }
        return SealedBody(
            text: message.text ?? message.snippet ?? "",
            html: message.html,
            ai: SealedBody.AI(summary: "The north gate is back online.", threadSummary: "Ada reported the gate is working.", actionItems: [ActionItem(text: "None")], phishingReasons: [])
        )
    }

    private static func decode<T: Decodable>(_ json: String) throws -> T {
        try JSONDecoder().decode(T.self, from: Data(json.utf8))
    }

    private static func decodeMessages(_ json: String) throws -> [Message] {
        try decode(json)
    }
}
