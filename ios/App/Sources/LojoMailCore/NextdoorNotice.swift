import Foundation

/// A Nextdoor notification in the shape of the Dec 2026 report: verified sender, junk tag,
/// and several tracking URLs of 500+ characters containing `%3D`, `&`, and `=`.
public enum NextdoorNotice {
    public static let senderEmail = "no-reply@rs.email.nextdoor.com"
    public static let senderName = "Nextdoor"
    public static let subject = "Jane Doe posted in your neighborhood"
    public static let endMarker = "End of Nextdoor notice"
    public static let junkLabel = "junk"

    public static let feedURL: String = {
        let ct = token("ct-feed", minimum: 180)
        let click = token("token", minimum: 180)
        let auto = token("auto", minimum: 180)
        return "https://nextdoor.com/news_feed/?ct=\(ct)&ec=eml_post&token=\(click)&au-to_token=\(auto)"
    }()

    public static let profileURL: String = {
        let ct = token("profile", minimum: 460)
        return "https://nextdoor.com/profile/01wqZqqhk-n-t2ysR/?ct=\(ct)&ec=eml_profile"
    }()

    /// Enough ordinary lines that the message is taller than an iPhone screen once the URLs are shortened.
    public static let filler: String = {
        let line = "The neighborhood reminder covers the park cleanup, the library sale, and the sidewalk after the rain."
        return Array(repeating: line, count: 30).joined(separator: " ")
    }()

    public static let plainText: String = """
    Jane Doe posted near you on Nextdoor.

    See the post (\(feedURL))

    You can also open the profile:
    \(profileURL)

    \(filler)

    You're receiving this because you joined your neighborhood.
    \(endMarker)
    """

    /// HTML part. Long URLs are the anchor text and also sit in the body in parentheses, the way the
    /// text/plain alternative does. A nowrap table is what lets one of them widen the web view.
    public static let html: String = """
    <!DOCTYPE html>
    <html>
    <head><meta charset="utf-8"><title>Nextdoor</title></head>
    <body>
    <p>Jane Doe posted near you on Nextdoor.</p>
    <p><a href="\(htmlEscape(feedURL))">See the post</a></p>
    <p>The same post as a raw link: <a href="\(htmlEscape(feedURL))" style="white-space:nowrap">\(htmlEscape(feedURL))</a></p>
    <table width="2400" style="white-space:nowrap"><tr><td>
    <a href="\(htmlEscape(profileURL))">\(htmlEscape(profileURL))</a>
    </td></tr></table>
    <p>Or copy this address: (\(htmlEscape(profileURL)))</p>
    <p>\(htmlEscape(filler))</p>
    <p>You're receiving this because you joined your neighborhood.</p>
    <p>\(endMarker)</p>
    </body>
    </html>
    """

    public static func token(_ salt: String, minimum: Int = 240) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
        let salts = Array(salt.unicodeScalars)
        var out = ""
        var index = 0
        while out.count < minimum {
            let saltValue = Int(salts[index % salts.count].value)
            out.append(alphabet[(saltValue + index * 17) % alphabet.count])
            index += 1
        }
        return out + "%3D"
    }

    private static func htmlEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "<", with: "&lt;")
    }
}
