import Foundation
import FSRS

public struct StudyAnswer: Sendable {
    public let mandarin: String
    public let meaning: String

    public init(for detail: EntryDetail) {
        mandarin = detail.mandarin
        meaning = detail.gloss
    }

    public var isEmpty: Bool { mandarin.isEmpty && meaning.isEmpty }
}

public enum ReviewGrade: Int, CaseIterable, Sendable {
    case again = 1, hard, good, easy
}

public struct StudyCard: Identifiable, Sendable {
    public let id: String
    public let entry: String
    public let due: Date
    public let repetitions: Int
}

public struct StudyCounts: Sendable {
    public let due: Int
    public let new: Int

    public init(due: Int = 0, new: Int = 0) {
        self.due = due
        self.new = new
    }
}

public enum StudyScope: Sendable {
    case savedList(String)
    case entries([String])
}

public struct SavedList: Identifiable, Hashable, Sendable {
    public static let favorites = "favorites"
    static let grammarName = "Grammatical Particles"
    public let id: String
    public let name: String
    public let count: Int
    public let usesCharacterGrid: Bool
}

public struct SavedListArchive: Codable, Sendable {
    private let version: Int
    public let name: String
    public let entries: [String]

    public init(name: String, entries: [String]) {
        version = 1
        self.name = name
        self.entries = entries
    }

    init(data: Data) throws {
        do {
            self = try JSONDecoder().decode(Self.self, from: data)
        } catch {
            throw StorageError("This file is not a HanGraph list.")
        }
        guard version == 1 else { throw StorageError("Unsupported list file version.") }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(self)
    }
}

public protocol SRSService: Sendable {
    var version: String { get }
    var parameters: FSRSParameters { get }
    func schedule(_ card: Card, at date: Date, grade: ReviewGrade) throws -> RecordLogItem
}

public struct FSRSScheduler: SRSService {
    public let version = "swift-fsrs/6.0.0"
    public let parameters = FSRSParameters(enableFuzz: false, enableShortTerm: true)

    public init() {}

    public func schedule(_ card: Card, at date: Date, grade: ReviewGrade) throws -> RecordLogItem {
        guard let rating = Rating(rawValue: grade.rawValue) else { throw StorageError("Invalid rating.") }
        return try FSRS(parameters: parameters).next(card: card, now: date, grade: rating)
    }
}
