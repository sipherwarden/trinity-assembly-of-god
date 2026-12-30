import SwiftUI
import WidgetKit

struct VerseEntry: TimelineEntry {
    var date: Date
    var reading: Trinity.Reading { Trinity.reading(date) }
}

struct VerseProvider: TimelineProvider {
    func placeholder(in context: Context) -> VerseEntry { VerseEntry(date: Date()) }
    func getSnapshot(in context: Context, completion: @escaping (VerseEntry) -> Void) {
        completion(VerseEntry(date: Date()))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<VerseEntry>) -> Void) {
        let now = Date()
        let calendar = Trinity.calendar
        let start = calendar.startOfDay(for: now)
        let entries = [VerseEntry(date: now)] + (1...7).compactMap { n -> VerseEntry? in
            guard let date = calendar.date(byAdding: .day, value: n, to: start) else { return nil }
            return VerseEntry(date: date)
        }
        completion(Timeline(entries: entries, policy: .atEnd))
    }
}

@main
struct TrinityVerseWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TrinityDailyReading", provider: VerseProvider()) { entry in
            VStack(alignment: .leading, spacing: 6) {
                Text("TRINITY").font(.caption.bold()).tracking(2)
                Text(entry.reading.text).font(.system(.body, design: .serif)).minimumScaleFactor(0.85)
                Text(entry.reading.reference + " · KJV").font(.caption.bold()).lineLimit(1)
            }
            .foregroundStyle(.white)
            .containerBackground(for: .widget) { Color(red: 0.15, green: 0.22, blue: 0.17) }
            .widgetURL(URL(string: "trinityjc://today"))
        }
        .configurationDisplayName("Today's Scripture")
        .description("A new reading from Trinity each day.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}
