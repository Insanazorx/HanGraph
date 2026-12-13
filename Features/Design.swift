import HanGraphCore
import SwiftUI

enum Theme {
    static let accent = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.34, blue: 0.39, alpha: 1)
            : UIColor(red: 0.72, green: 0.14, blue: 0.19, alpha: 1)
    })
    static let page = Color(uiColor: .systemBackground)
    static let divider = Color(uiColor: .separator)
    static let inset: CGFloat = 16
}

extension View {
    func dictionaryList() -> some View {
        listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Theme.page)
            .environment(\.defaultMinListRowHeight, 46)
            .navigationBarTitleDisplayMode(.inline)
    }
}

extension ReadingSystem {
    var label: LocalizedStringKey {
        switch self {
        case .mandarin: "Mandarin"
        case .cantonese: "Cantonese"
        case .on, .onRomaji: "Japanese On"
        case .vietnamese: "Sino-Vietnamese"
        case .korean: "Sino-Korean"
        }
    }
}

struct ResultRow: View {
    let entry: EntrySummary
    var note: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 9) { glyph; readings }
                VStack(alignment: .leading, spacing: 3) { glyph; readings }
            }
            if !entry.gloss.isEmpty {
                Text(note ?? entry.gloss.replacingOccurrences(of: "\n", with: " · "))
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if let note {
                Text(note).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
            }
        }
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var glyph: some View {
        Text(entry.glyph).font(.title3.weight(.semibold)).foregroundStyle(.primary)
    }

    private var readings: some View {
        Text(entry.preview).font(.subheadline).foregroundStyle(Theme.accent)
    }
}

struct EmptyState: View {
    let title: LocalizedStringKey
    let icon: String

    var body: some View {
        ContentUnavailableView(title, systemImage: icon)
            .background(Theme.page)
    }
}
