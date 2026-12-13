import Foundation

public struct DailyWord: Sendable {
    public static let hour = 9
    public let day: Int
    public let date: Date
    public let entry: EntrySummary
    public var title: String { "\(entry.glyph) · \(entry.preview)" }
    public var meaning: String { String(entry.gloss.prefix { $0 != "\n" }) }

    // Each valid day of the month has one recurring slot, even after a long offline period.
    public static func upcoming(_ entries: [EntrySummary], after now: Date,
                                timeZone: TimeZone = .current) -> [DailyWord] {
        guard !entries.isEmpty else { return [] }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return (1...31).compactMap { day in
            let match = DateComponents(day: day, hour: hour, minute: 0, second: 0)
            guard let date = calendar.nextDate(after: now, matching: match, matchingPolicy: .strict),
                  let ordinal = calendar.ordinality(of: .day, in: .era, for: date) else { return nil }
            return DailyWord(day: day, date: date, entry: entries[ordinal % entries.count])
        }
    }
}
