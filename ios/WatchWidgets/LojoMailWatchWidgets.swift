import SwiftUI
import WidgetKit

private enum WatchWidgetChrome {
    static let appGroup = "group.com.lojo.Mail"
    static let unreadDefaultsKey = "watch.unreadCount"
    static let complicationKind = "LojoMailUnread"
}

struct UnreadEntry: TimelineEntry {
    let date: Date
    let unread: Int
}

struct UnreadProvider: TimelineProvider {
    func placeholder(in context: Context) -> UnreadEntry {
        UnreadEntry(date: Date(), unread: 0)
    }

    func getSnapshot(in context: Context, completion: @escaping (UnreadEntry) -> Void) {
        completion(UnreadEntry(date: Date(), unread: currentUnread()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UnreadEntry>) -> Void) {
        let entry = UnreadEntry(date: Date(), unread: currentUnread())
        completion(Timeline(entries: [entry], policy: .after(Date().addingTimeInterval(15 * 60))))
    }

    private func currentUnread() -> Int {
        let defaults = UserDefaults(suiteName: WatchWidgetChrome.appGroup) ?? .standard
        return defaults.integer(forKey: WatchWidgetChrome.unreadDefaultsKey)
    }
}

struct UnreadComplicationView: View {
    var entry: UnreadEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: "envelope.fill")
                    Text("\(entry.unread)")
                        .font(.headline)
                }
            }
        case .accessoryRectangular:
            HStack {
                Image(systemName: "envelope.fill")
                Text(entry.unread == 1 ? "1 unread" : "\(entry.unread) unread")
            }
        case .accessoryInline:
            Text(entry.unread == 1 ? "1 unread" : "\(entry.unread) unread")
        case .accessoryCorner:
            Text("\(entry.unread)")
        default:
            Text("\(entry.unread)")
        }
    }
}

struct LojoMailUnreadComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WatchWidgetChrome.complicationKind, provider: UnreadProvider()) { entry in
            UnreadComplicationView(entry: entry)
        }
        .configurationDisplayName("Unread Mail")
        .description("Unread conversations in the LOJO Mail Inbox.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}

@main
struct LojoMailWatchWidgets: WidgetBundle {
    var body: some Widget {
        LojoMailUnreadComplication()
    }
}
