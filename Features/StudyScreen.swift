import HanGraphCore
import SwiftUI

struct StudyScreen: View {
    let model: AppModel
    @State private var lists: [SavedList] = []
    @State private var joyoCount = 0

    var body: some View {
        List {
            if joyoCount > 0 {
                let kind = ListDetail.Kind.joyoMandarin
                NavigationLink(value: DictionaryRoute.list(kind)) {
                    ListMenuRow(title: kind.title, icon: "character.book.closed", count: joyoCount)
                }
            }
            ForEach(lists) { list in
                NavigationLink(value: DictionaryRoute.list(.saved(list))) {
                    ListMenuRow(title: list.title, icon: list.icon, count: list.count)
                }
            }
        }
        .dictionaryList()
        .navigationTitle("Study")
        .task(id: model.revision) {
            do {
                lists = try await model.user.lists().filter { $0.count > 0 }
                joyoCount = try await model.dictionary.joyoMandarinCount()
            } catch { model.report(error) }
        }
    }
}

private struct ReviewItem: Identifiable {
    var id: String { card.id }
    let card: StudyCard
    let glyph: String
    let answer: StudyAnswer
}

struct ReviewSession: View {
    enum Target: Identifiable {
        case saved(SavedList)
        case joyoMandarin
        case grammar(GrammarSection)
        case frequency(CharacterBand)

        var id: String {
            switch self {
            case .saved(let list): list.id
            case .joyoMandarin: "joyoMandarin"
            case .grammar(let section): "grammar/" + section.id
            case .frequency(let band): "frequency/" + band.title
            }
        }

        var title: Text {
            switch self {
            case .saved(let list): list.title
            case .joyoMandarin: ListDetail.Kind.joyoMandarin.title
            case .grammar(let section): Text(section.title)
            case .frequency(let band): Text(band.title)
            }
        }
    }

    let model: AppModel
    let target: Target
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeSize
    @GestureState private var drag: DragGesture.Value?
    @State private var items: [ReviewItem] = []
    @State private var index = 0
    @State private var revealed = false
    @State private var busy = false
    @State private var departure: CGSize?
    @State private var dictionaryItem: ReviewItem?
    @State private var loaded = false
    @State private var errorText: String?
    @ScaledMetric(relativeTo: .largeTitle) private var cardGlyph = 70.0
    @ScaledMetric(relativeTo: .body) private var footerHeight = 78.0

    private static let palette = [
        (Color(red: 0.79, green: 0.15, blue: 0.32), Color.white),
        (Color(red: 0.30, green: 0.85, blue: 0.55), Color.black),
        (Color(red: 0.11, green: 0.34, blue: 0.83), Color.white),
        (Color(red: 1.00, green: 0.83, blue: 0.26), Color.black),
        (Color(red: 1.00, green: 0.54, blue: 0.24), Color.black),
    ]

    var body: some View {
        VStack(spacing: 9) {
            header.padding(.horizontal, 20)
            if items.indices.contains(index) {
                let item = items[index]
                if typeSize.isAccessibilitySize {
                    ScrollView {
                        deck(item).frame(height: 430)
                        controls.padding(.horizontal, 20)
                    }
                } else {
                    deck(item)
                    controls.padding(.horizontal, 20)
                }
            } else if loaded {
                EmptyState(title: items.isEmpty ? "No due cards" : "Done", icon: "checkmark.circle")
            } else {
                Spacer()
                ProgressView()
                Spacer()
            }
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page.ignoresSafeArea())
        .task { await load() }
        .sheet(item: $dictionaryItem) { item in
            NavigationStack {
                EntryScreen(id: item.card.entry, model: model)
                    .dictionaryDestinations(model)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Close", systemImage: "xmark") { dictionaryItem = nil }
                                .labelStyle(.iconOnly)
                                .accessibilityIdentifier("closeReviewEntry")
                        }
                    }
            }
            .tint(Theme.accent)
        }
        .alert("Study", isPresented: Binding(get: { errorText != nil }, set: { if !$0 { errorText = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(errorText ?? "") }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button { dismiss() } label: {
                Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                    .font(.title3).frame(width: 44, height: 44)
            }
            VStack(alignment: .leading, spacing: 5) {
                ProgressView(value: Double(index), total: Double(max(1, items.count)))
                    .accessibilityLabel("Review progress")
                HStack {
                    target.title.lineLimit(1)
                    Spacer()
                    Text("\(items.count - index)").monospacedDigit()
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func deck(_ item: ReviewItem) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let cardWidth = min(width * 0.79, 420)
            let cardHeight = max(0, min(geometry.size.height - 34, cardWidth * 1.43))
            let offset = departure ?? drag?.translation ?? .zero

            ZStack {
                ForEach([2, 1], id: \.self) { depth in
                    if items.indices.contains(index + depth) {
                        let position = index + depth
                        face(items[position], position: position, showAnswer: false)
                            .frame(width: cardWidth, height: cardHeight)
                            .scaleEffect(1 - CGFloat(depth) * 0.045)
                            .rotationEffect(.degrees(Double(depth) * 1.8))
                            .offset(x: CGFloat(depth) * 10, y: CGFloat(depth) * 13)
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                    }
                }

                FlippingCard(progress: revealed ? 1 : 0) { back in
                    face(item, position: index, showAnswer: back)
                }
                    .frame(width: cardWidth, height: cardHeight)
                    .contentShape(.rect(cornerRadius: 21))
                    .onTapGesture { tap(item) }
                    .simultaneousGesture(swipe(item, width: width))
                    .accessibilityElement(children: .contain)
                    .accessibilityIdentifier("reviewCard")
                    .accessibilityActions {
                        if revealed {
                            Button("Details") { tap(item) }
                            Button("Hard") { rate(.hard, item: item) }
                            Button("Easy") { rate(.easy, item: item) }
                        } else {
                            Button("Show Answer", action: reveal)
                        }
                        Button("Forgot") { rate(.again, item: item) }
                        Button("Remembered") { rate(.good, item: item) }
                    }
                    .rotationEffect(.degrees(reduceMotion ? 0 : -3 + Double(max(-13, min(13, offset.width / 17)))))
                    .offset(x: -8 + offset.width, y: -12 + offset.height)
                    .animation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.83), value: drag == nil)
                    .allowsHitTesting(!busy)
                    .id(item.id)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .coordinateSpace(.named("reviewDeck"))
            .sensoryFeedback(.selection, trigger: drag.flatMap { grade(for: $0, width: width) }) { _, next in
                next != nil
            }
        }
    }

    private func face(_ item: ReviewItem, position: Int, showAnswer: Bool) -> some View {
        let (background, foreground) = Self.palette[position % Self.palette.count]
        let sentence = item.card.entry.hasPrefix("ex:")
        return VStack(spacing: 10) {
            Text(item.glyph)
                .font(.system(size: sentence ? cardGlyph * 0.5 : cardGlyph, weight: .medium))
                .minimumScaleFactor(0.35)
                .lineLimit(sentence ? 5 : 1)
                .multilineTextAlignment(.center)
            if showAnswer {
                ViewThatFits(in: .vertical) {
                    answer(item).fixedSize(horizontal: false, vertical: true)
                    ScrollView {
                        answer(item)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                }
                .frame(maxHeight: typeSize.isAccessibilitySize ? 200 : 176)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(foreground)
        .background(background, in: .rect(cornerRadius: 21))
        .overlay { RoundedRectangle(cornerRadius: 21).strokeBorder(.black.opacity(0.10)) }
        .shadow(color: .black.opacity(0.22), radius: 12, y: 5)
    }

    private func answer(_ item: ReviewItem) -> some View {
        VStack(spacing: 8) {
            if !item.answer.mandarin.isEmpty {
                Text(item.answer.mandarin)
                    .font(.title2.weight(.semibold))
                    .accessibilityIdentifier("reviewMandarin")
            }
            if !item.answer.meaning.isEmpty {
                Text(item.answer.meaning)
                    .font(.body)
                    .accessibilityIdentifier("reviewMeaning")
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
    }

    private func swipe(_ item: ReviewItem, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 8, coordinateSpace: .named("reviewDeck"))
            .updating($drag) { value, state, transaction in
                guard !busy else { return }
                transaction.animation = nil
                state = value
            }
            .onEnded { value in
                guard let grade = grade(for: value, width: width) else { return }
                rate(grade, item: item, swipe: value.translation, width: width)
            }
    }

    private func grade(for drag: DragGesture.Value, width: CGFloat) -> ReviewGrade? {
        let dx = drag.translation.width
        guard abs(dx) >= width * 0.23 else { return nil }
        let atEdge = dx < 0 ? drag.location.x <= width * 0.20 : drag.location.x >= width * 0.80
        guard atEdge || abs(dx) >= width * 0.32 else { return nil }
        return dx < 0 ? .again : .good
    }

    @ViewBuilder
    private var controls: some View {
        if revealed {
            Color.clear.frame(height: footerHeight).accessibilityHidden(true)
        } else {
            VStack(spacing: 5) {
                Button(action: reveal) {
                    Text("Show Answer").frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                HStack {
                    Label("Forgot", systemImage: "arrow.left")
                    Spacer()
                    HStack(spacing: 5) {
                        Text("Remembered")
                        Image(systemName: "arrow.right")
                    }
                }
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            }
            .disabled(busy)
            .controlSize(.regular)
        }
    }

    private func tap(_ item: ReviewItem) {
        guard !busy else { return }
        if revealed {
            dictionaryItem = item
        } else {
            reveal()
        }
    }

    private func reveal() {
        guard !busy, !revealed else { return }
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.36)) { revealed = true }
    }

    private func prepareQueue() async throws -> [StudyCard] {
        let scope: StudyScope
        switch target {
        case .frequency(let band):
            return try await model.user.prepareReview(in: band, dictionary: model.dictionary)
        case .saved(let list): scope = .savedList(list.id)
        case .grammar(let section): scope = .entries(section.entries.map(\.id))
        case .joyoMandarin: scope = .entries(try await model.dictionary.joyoMandarinEntries().map(\.id))
        }
        let ids = try await model.user.entriesMissingCards(in: scope)
        var details: [EntryDetail] = []
        for id in ids {
            try Task.checkCancellation()
            if let detail = try await model.dictionary.detail(id) { details.append(detail) }
        }
        try Task.checkCancellation()
        return try await model.user.prepareReview(in: scope, details: details)
    }

    private func load() async {
        guard !loaded else { return }
        do {
            let queue = try await prepareQueue()
            model.changed()
            var session: [ReviewItem] = []
            for card in queue {
                try Task.checkCancellation()
                if let detail = try await model.dictionary.detail(card.entry) {
                    let answer = StudyAnswer(for: detail)
                    if !answer.isEmpty { session.append(ReviewItem(card: card, glyph: detail.entry.glyph, answer: answer)) }
                }
            }
            try Task.checkCancellation()
            items = session
            loaded = true
        } catch is CancellationError {
            return
        } catch {
            errorText = error.localizedDescription
            loaded = true
        }
    }

    private func rate(_ grade: ReviewGrade, item: ReviewItem, swipe: CGSize? = nil, width: CGFloat = 0) {
        guard !busy else { return }
        busy = true
        departure = swipe
        Task {
            defer { busy = false }
            do {
                try await model.user.review(item.card, grade: grade)
                if let swipe, !reduceMotion {
                    withAnimation(.easeOut(duration: 0.18)) {
                        departure = CGSize(width: (grade == .again ? -1 : 1) * (width + 60), height: swipe.height)
                    }
                    try? await Task.sleep(for: .milliseconds(180))
                }
                departure = nil
                revealed = false
                index += 1
                model.changed()
            } catch {
                withAnimation(reduceMotion ? nil : .spring(response: 0.30)) { departure = nil }
                errorText = error.localizedDescription
            }
        }
    }
}

/// Swap content when the card is edge-on. The enclosing drag surface never rotates away.
private struct FlippingCard<Face: View>: View, Animatable {
    nonisolated var progress: Double
    let face: @MainActor (Bool) -> Face

    nonisolated var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let back = progress >= 0.5
        face(back)
            .transaction { $0.animation = nil }
            .rotation3DEffect(.degrees((back ? progress - 1 : progress) * 180),
                              axis: (x: 0, y: 1, z: 0), perspective: 0.55)
    }
}
