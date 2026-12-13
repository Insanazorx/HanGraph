import Foundation
import FSRS

public actor UserStore {
    private let db: SQLite
    private let srs: any SRSService
    private static let sessionLimit = 30

    private enum CardFamily: String {
        case combined, reading, meaning
    }

    public init(url: URL, scheduler: any SRSService = FSRSScheduler()) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let connection = try SQLite(url: url)
        try Self.migrate(connection)
        db = connection
        srs = scheduler
    }

    public static func openDefault() throws -> UserStore {
        let support = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                  appropriateFor: nil, create: true)
        return try UserStore(url: support.appendingPathComponent("HanGraph/Progress.sqlite"))
    }

    private static func migrate(_ db: SQLite) throws {
        try db.transaction {
            let version = try db.query("PRAGMA user_version").first?.first?.int ?? 0
            guard version <= 5 else { throw StorageError("An update to HanGraph is required to open this progress.") }
            if version == 0 {
                try db.script("""
                    CREATE TABLE list(id TEXT PRIMARY KEY, name TEXT NOT NULL, created REAL NOT NULL);
                    INSERT INTO list VALUES('favorites','',0);
                    CREATE TABLE list_entry(
                      list TEXT NOT NULL REFERENCES list(id) ON DELETE CASCADE, entry TEXT NOT NULL,
                      added REAL NOT NULL, PRIMARY KEY(list, entry));
                    CREATE TABLE history(entry TEXT PRIMARY KEY, opened REAL NOT NULL);
                    CREATE TABLE note(entry TEXT PRIMARY KEY, body TEXT NOT NULL);
                    CREATE TABLE known_japanese(entry TEXT PRIMARY KEY, added REAL NOT NULL);
                    CREATE TABLE card(
                      id TEXT PRIMARY KEY, entry TEXT NOT NULL, family TEXT NOT NULL,
                      due REAL NOT NULL, reps INTEGER NOT NULL, state TEXT NOT NULL,
                      UNIQUE(entry,family));
                    CREATE TABLE review(
                      card TEXT NOT NULL REFERENCES card(id) ON DELETE CASCADE, rep INTEGER NOT NULL,
                      reviewed REAL NOT NULL, rating INTEGER NOT NULL, algorithm TEXT NOT NULL,
                      parameters TEXT NOT NULL, log TEXT NOT NULL, PRIMARY KEY(card,rep));
                    PRAGMA user_version=1;
                    """)
            }
            if version <= 1 {
                try db.script("""
                    ALTER TABLE card ADD COLUMN buried_until REAL NOT NULL DEFAULT 0;
                    CREATE INDEX card_due ON card(due, buried_until);
                    PRAGMA user_version=2;
                    """)
            }
            if version <= 2 {
                try db.script("""
                    ALTER TABLE card ADD COLUMN active INTEGER NOT NULL DEFAULT 0 CHECK(active IN (0,1));
                    DROP INDEX card_due;
                    CREATE INDEX card_due ON card(due) WHERE active=1;
                    CREATE UNIQUE INDEX card_active_entry ON card(entry) WHERE active=1;
                    PRAGMA user_version=3;
                    """)
                try Self.activateLegacyCards(db)
            }
            if version <= 3 {
                try db.script("""
                    CREATE TABLE IF NOT EXISTS installed_list(resource TEXT PRIMARY KEY);
                    PRAGMA user_version=4;
                    """)
            }
            if version <= 4 {
                try db.script("""
                    ALTER TABLE installed_list ADD COLUMN revision INTEGER NOT NULL DEFAULT 1;
                    ALTER TABLE installed_list ADD COLUMN list_id TEXT REFERENCES list(id) ON DELETE SET NULL;
                    PRAGMA user_version=5;
                    """)
            }
        }
    }

    private static func activateLegacyCards(_ db: SQLite) throws {
        // Prefer a reviewed card and then the earliest due. Retain both states and review logs.
        try db.run("""
            WITH ranked AS (
              SELECT id,row_number() OVER(PARTITION BY entry ORDER BY (reps=0),due,reps DESC,id) AS position
              FROM card
            )
            UPDATE card SET active=1 WHERE id IN (SELECT id FROM ranked WHERE position=1)
            """)
    }

    public func lists() throws -> [SavedList] {
        try db.query("""
            SELECT l.id,l.name,count(le.entry), EXISTS(
              SELECT 1 FROM installed_list WHERE resource=? AND list_id=l.id
            ) FROM list l LEFT JOIN list_entry le ON l.id=le.list
            GROUP BY l.id ORDER BY l.created,l.id
            """, [.text(SavedList.grammarName)]).map {
                SavedList(id: $0[0].string, name: $0[1].string, count: $0[2].int,
                          usesCharacterGrid: $0[3].int == 1 || $0[1].string == SavedList.grammarName)
            }
    }

    @discardableResult
    public func createList(_ proposed: String, at date: Date = .now) throws -> String? {
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let id = UUID().uuidString
        try db.run("INSERT INTO list VALUES(?,?,?)", [.text(id), .text(name), .real(date.timeIntervalSince1970)])
        return id
    }

    public func renameList(_ id: String, to proposed: String) throws {
        let name = proposed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id != SavedList.favorites, !name.isEmpty else { return }
        try db.run("UPDATE list SET name=? WHERE id=?", [.text(name), .text(id)])
    }

    public func createList(_ name: String, entries: [String]) throws -> String {
        try db.transaction {
            try insertList(SavedListArchive(name: name, entries: entries), at: .now)
        }
    }

    public func setMembership(_ id: String, entries: [String], included: Bool) throws {
        try db.transaction {
            if included {
                try append(entries, to: id, at: .now)
            } else {
                for entry in entries { try setMembership(id, entry: entry, included: false) }
            }
        }
    }

    public func sharedMemberships(for entries: [String]) throws -> Set<String> {
        guard let first = entries.first else { return [] }
        var result = try memberships(for: first)
        for entry in entries.dropFirst() {
            if result.isEmpty { break }
            result.formIntersection(try memberships(for: entry))
        }
        return result
    }

    public func deleteList(_ id: String) throws {
        guard id != SavedList.favorites else { return }
        try db.run("DELETE FROM list WHERE id=?", [.text(id)])
    }

    public func setMembership(_ id: String, entry: String, included: Bool, at date: Date = .now) throws {
        let key: [SQLValue] = [.text(id), .text(entry)]
        if included {
            try db.run("INSERT OR IGNORE INTO list_entry VALUES(?,?,?)", key + [.real(date.timeIntervalSince1970)])
        } else {
            try db.run("DELETE FROM list_entry WHERE list=? AND entry=?", key)
        }
    }

    public func memberships(for entry: String) throws -> Set<String> {
        Set(try db.query("SELECT list FROM list_entry WHERE entry=?", [.text(entry)]).map { $0[0].string })
    }

    public func entries(in list: String) throws -> [String] {
        try db.query("SELECT entry FROM list_entry WHERE list=? ORDER BY added DESC,entry", [.text(list)])
            .map { $0[0].string }
    }

    public func entries(inAnyOf lists: Set<String>) throws -> Set<String> {
        try Set(lists.flatMap { try entries(in: $0) })
    }

    public func listArchive(_ id: String) throws -> SavedListArchive {
        try db.transaction {
            guard let row = try db.query("SELECT name FROM list WHERE id=?", [.text(id)]).first else {
                throw StorageError("The list no longer exists.")
            }
            let name = id == SavedList.favorites ? "Favorites" : row[0].string
            return SavedListArchive(name: name, entries: try entries(in: id))
        }
    }

    @discardableResult
    public func importList(_ data: Data, dictionary: SQLiteDictionary, at date: Date = .now) async throws -> String {
        let archive = try await validatedList(data, dictionary: dictionary)
        return try db.transaction { try insertList(archive, at: date) }
    }

    @discardableResult
    public func installParticleList(dictionary: SQLiteDictionary) async throws -> Bool {
        let resource = SavedList.grammarName
        let revision = 2
        let query = "SELECT revision,list_id FROM installed_list WHERE resource=?"
        let key = [SQLValue.text(resource)]
        if let installed = try db.query(query, key).first, installed[0].int >= revision { return false }
        guard let url = DictionaryResources.url(resource, extension: "json") else {
            throw StorageError("The particle list is missing.")
        }
        let archive = try await validatedList(Data(contentsOf: url), dictionary: dictionary)
        return try db.transaction {
            let previous = try db.query(query, key).first
            if let previous, previous[0].int >= revision { return false }
            // Revision 1 only tracked the installation. Its 30 IDs remain the prefix of revision 2.
            let original = Set(archive.entries.prefix(30))
            var target = previous?[1].string ?? ""
            let saved = try lists().filter { $0.id != SavedList.favorites }
            if target.isEmpty {
                for list in saved where list.name == archive.name {
                    let members = Set(try entries(in: list.id))
                    if !members.isDisjoint(with: original) {
                        target = list.id
                        break
                    }
                }
            }
            if previous != nil && target.isEmpty {
                // A renamed original is recognizable by its complete membership.
                let matches = try saved.filter { try original.isSubset(of: entries(in: $0.id)) }
                if matches.count == 1 { target = matches[0].id }
            }
            var changed = false
            if !target.isEmpty {
                let existing = Set(try entries(in: target))
                let start = try db.query("SELECT min(added) FROM list_entry WHERE list=?", [.text(target)])
                    .first?.first?.double ?? Date.now.timeIntervalSince1970
                let additions = archive.entries.filter {
                    !existing.contains($0) && (previous == nil || !original.contains($0))
                }
                try append(additions, to: target, at: Date(timeIntervalSince1970: start - 1))
                changed = !additions.isEmpty
            } else if previous == nil {
                target = try insertList(archive, at: .now)
                changed = true
            }
            try db.run("""
                INSERT INTO installed_list(resource,revision,list_id) VALUES(?,?,?)
                ON CONFLICT(resource) DO UPDATE SET revision=excluded.revision,list_id=excluded.list_id
                """, [.text(resource), .integer(revision), target.isEmpty ? .null : .text(target)])
            return changed
        }
    }

    private func validatedList(_ data: Data, dictionary: SQLiteDictionary) async throws -> SavedListArchive {
        let archive = try SavedListArchive(data: data)
        var seen = Set<String>()
        let entries = archive.entries.filter { seen.insert($0).inserted }
        guard try await dictionary.summaries(entries).count == entries.count else {
            throw StorageError("Some list entries are unavailable in this dictionary.")
        }
        try Task.checkCancellation()
        return SavedListArchive(name: archive.name, entries: entries)
    }

    private func insertList(_ archive: SavedListArchive, at date: Date) throws -> String {
        guard let id = try createList(archive.name, at: date) else {
            throw StorageError("The list name is missing.")
        }
        try append(archive.entries, to: id, at: date)
        return id
    }

    private func append(_ entries: [String], to id: String, at date: Date) throws {
        // Added timestamps decrease in archive order so the first entry remains at the top.
        for (offset, entry) in entries.enumerated() {
            try setMembership(id, entry: entry, included: true,
                              at: date.addingTimeInterval(-Double(offset) / 1000))
        }
    }

    public func recordVisit(_ entry: String, at date: Date = .now) throws {
        try db.run("INSERT INTO history VALUES(?,?) ON CONFLICT(entry) DO UPDATE SET opened=excluded.opened",
                   [.text(entry), .real(date.timeIntervalSince1970)])
    }

    public func history() throws -> [String] {
        try db.query("SELECT entry FROM history ORDER BY opened DESC,entry LIMIT 200").map { $0[0].string }
    }

    public func notes() throws -> [String] {
        try db.query("SELECT entry FROM note ORDER BY entry").map { $0[0].string }
    }

    public func note(for entry: String) throws -> String {
        try db.query("SELECT body FROM note WHERE entry=?", [.text(entry)]).first?.first?.string ?? ""
    }

    public func setNote(_ body: String, for entry: String) throws {
        if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            try db.run("DELETE FROM note WHERE entry=?", [.text(entry)])
        } else {
            try db.run("INSERT INTO note VALUES(?,?) ON CONFLICT(entry) DO UPDATE SET body=excluded.body",
                       [.text(entry), .text(body)])
        }
    }

    public func knownJapanese() throws -> [String] {
        try db.query("SELECT entry FROM known_japanese ORDER BY added DESC,entry").map { $0[0].string }
    }

    public func knowsJapanese(_ entry: String) throws -> Bool {
        try !db.query("SELECT 1 FROM known_japanese WHERE entry=?", [.text(entry)]).isEmpty
    }

    public func setKnownJapanese(_ entry: String, known: Bool, at date: Date = .now) throws {
        if known {
            try db.run("INSERT OR IGNORE INTO known_japanese VALUES(?,?)",
                       [.text(entry), .real(date.timeIntervalSince1970)])
        } else {
            try db.run("DELETE FROM known_japanese WHERE entry=?", [.text(entry)])
        }
    }

    @discardableResult
    public func addCard(for detail: EntryDetail, at date: Date = .now) throws -> Bool {
        guard !StudyAnswer(for: detail).isEmpty else { return false }
        return try insertCard(for: detail.entry.id, at: date)
    }

    @discardableResult
    private func insertCard(for entry: String, at date: Date) throws -> Bool {
        let family = CardFamily.combined.rawValue
        return try db.run("""
            INSERT INTO card(id,entry,family,due,reps,state,active) VALUES(?,?,?,?,0,?,1)
            ON CONFLICT(entry) WHERE active=1 DO NOTHING
            """, [.text("\(entry)/\(family)"), .text(entry), .text(family),
                  .real(date.timeIntervalSince1970), .text(try encode(Card(due: date)))]) == 1
    }

    public func entriesMissingCards(in scope: StudyScope) throws -> [String] {
        let members = try membership(in: scope)
        return try db.query("""
            SELECT member.entry FROM (\(members.query)) member
            WHERE NOT EXISTS (SELECT 1 FROM card WHERE entry=member.entry AND active=1)
            ORDER BY member.entry
            """, [members.binding]).map { $0[0].string }
    }

    public func prepareReview(in scope: StudyScope, details: [EntryDetail], at date: Date = .now) throws -> [StudyCard] {
        let members = try membership(in: scope)
        return try db.transaction {
            let ids = Set(try db.query(members.query, [members.binding]).map { $0[0].string })
            for detail in details where ids.contains(detail.entry.id) {
                try addCard(for: detail, at: date)
            }
            return try queue(scope: members, at: date, limit: Self.sessionLimit)
        }
    }

    public func prepareReview(in band: CharacterBand, dictionary: SQLiteDictionary,
                              at date: Date = .now) async throws -> [StudyCard] {
        let ranked = try await dictionary.reviewableCharacterIDs(in: band)
        try Task.checkCancellation()
        let scope = StudyScope.entries(ranked)
        return try db.transaction {
            for entry in try entriesMissingCards(in: scope) {
                try Task.checkCancellation()
                try insertCard(for: entry, at: date)
            }
            // Preserve FSRS due order. Introduce unseen cards in Mandarin frequency order,
            // even when some were previously enrolled through another list.
            let eligible = try queue(scope: membership(in: scope), at: date, limit: ranked.count)
            let due = eligible.filter { $0.repetitions > 0 }
            let fresh = Dictionary(uniqueKeysWithValues: eligible.filter { $0.repetitions == 0 }.map { ($0.entry, $0) })
            return Array((due + ranked.compactMap { fresh[$0] }).prefix(Self.sessionLimit))
        }
    }

    private struct Membership {
        let query: String
        let binding: SQLValue
    }

    private func membership(in scope: StudyScope) throws -> Membership {
        switch scope {
        case .savedList(let id):
            return Membership(query: "SELECT entry FROM list_entry WHERE list=?1", binding: .text(id))
        case .entries(let ids):
            // One binding supports the full repertoire without a variable per entry.
            return Membership(query: "SELECT value AS entry FROM json_each(?1)", binding: .text(try encode(ids)))
        }
    }

    public func counts(at date: Date = .now) throws -> StudyCounts {
        let rows = try db.query("""
            SELECT coalesce(sum(reps>0),0),coalesce(sum(reps=0),0) FROM card
            WHERE active=1 AND due<=?1
            """, [.real(date.timeIntervalSince1970)])
        return StudyCounts(due: rows[0][0].int, new: rows[0][1].int)
    }

    public func queue(at date: Date = .now, limit: Int = 30) throws -> [StudyCard] {
        try queue(scope: nil, at: date, limit: limit)
    }

    private func queue(scope: Membership?, at date: Date, limit: Int) throws -> [StudyCard] {
        let members = scope.map { "AND entry IN (\($0.query))" } ?? ""
        return try db.query("""
            SELECT id,entry,due,reps FROM card WHERE active=1 AND due<=?2 \(members)
            ORDER BY (reps=0),due,id LIMIT ?3
            """, [scope?.binding ?? .null, .real(date.timeIntervalSince1970), .integer(limit)]).map { row in
                StudyCard(id: row[0].string, entry: row[1].string,
                          due: Date(timeIntervalSince1970: row[2].double), repetitions: row[3].int)
            }
    }

    @discardableResult
    public func review(_ card: StudyCard, grade: ReviewGrade, at date: Date = .now) throws -> Date {
        try db.transaction {
            let timestamp = date.timeIntervalSince1970
            guard let row = try db.query("""
                SELECT state FROM card WHERE id=? AND reps=? AND due=? AND due<=? AND active=1
                """, [.text(card.id), .integer(card.repetitions), .real(card.due.timeIntervalSince1970),
                      .real(timestamp)]).first else {
                throw StorageError("This card is no longer due.")
            }
            let before = try JSONDecoder().decode(Card.self, from: Data(row[0].string.utf8))
            let result = try srs.schedule(before, at: date, grade: grade)
            let next = result.card
            try db.run("UPDATE card SET due=?,reps=?,state=? WHERE id=?",
                       [.real(next.due.timeIntervalSince1970), .integer(next.reps),
                        .text(try encode(next)), .text(card.id)])
            try db.run("INSERT INTO review VALUES(?,?,?,?,?,?,?)",
                       [.text(card.id), .integer(next.reps), .real(timestamp), .integer(grade.rawValue),
                        .text(srs.version), .text(try encode(srs.parameters)), .text(try encode(result.log))])
            return next.due
        }
    }

    public func reviewCount() throws -> Int {
        try db.query("SELECT count(*) FROM review")[0][0].int
    }

    // Parent tables precede their children for restoration.
    private static let backupTables = [
        "list", "list_entry", "history", "note", "known_japanese", "card", "review",
    ]

    private struct Backup: Codable {
        let version: Int
        let tables: [String: [[SQLValue]]]
    }

    public func exportProgress() throws -> Data {
        try db.transaction {
            var tables: [String: [[SQLValue]]] = [:]
            for table in Self.backupTables {
                tables[table] = try db.query("SELECT * FROM \(table) ORDER BY rowid")
            }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            return try encoder.encode(Backup(version: 3, tables: tables))
        }
    }

    public func importProgress(_ data: Data) throws {
        let backup = try JSONDecoder().decode(Backup.self, from: data)
        guard (1...3).contains(backup.version), Set(backup.tables.keys) == Set(Self.backupTables) else {
            throw StorageError("Unsupported progress backup.")
        }
        let widths = [3, 3, 2, 2, 2, 8, 7]
        try db.transaction {
            for table in Self.backupTables.reversed() { try db.run("DELETE FROM \(table)") }
            for (table, width) in zip(Self.backupTables, widths) {
                for var row in backup.tables[table, default: []] {
                    let expectedWidth = table == "card" ? width - (3 - backup.version) : width
                    guard row.count == expectedWidth else { throw StorageError("Invalid progress row.") }
                    if table == "card" {
                        if backup.version == 1 { row.append(.real(0)) }
                        if backup.version < 3 { row.append(.integer(0)) }
                        let card = try JSONDecoder().decode(Card.self, from: Data(row[5].string.utf8))
                        guard let family = CardFamily(rawValue: row[2].string),
                              family != .combined || backup.version == 3,
                              case let .integer(active) = row[7], (0...1).contains(active),
                              row[0].string == "\(row[1].string)/\(family.rawValue)",
                              card.reps == row[4].int, card.reps >= 0,
                              abs(card.due.timeIntervalSince1970 - row[3].double) < 0.001 else {
                            throw StorageError("Invalid card state.")
                        }
                    }
                    if table == "review" {
                        guard ReviewGrade(rawValue: row[3].int) != nil, !row[4].string.isEmpty else {
                            throw StorageError("Invalid review.")
                        }
                        _ = try JSONDecoder().decode(FSRSParameters.self, from: Data(row[5].string.utf8))
                        _ = try JSONDecoder().decode(ReviewLog.self, from: Data(row[6].string.utf8))
                    }
                    let placeholders = Array(repeating: "?", count: width).joined(separator: ",")
                    try db.run("INSERT INTO \(table) VALUES(\(placeholders))", row)
                }
            }
            guard try !db.query("SELECT 1 FROM list WHERE id='favorites'").isEmpty else {
                throw StorageError("The favorites list is missing from the backup.")
            }
            if backup.version < 3 { try Self.activateLegacyCards(db) }
            let inactive = try db.query("SELECT 1 FROM card GROUP BY entry HAVING sum(active)<>1 LIMIT 1")
            guard inactive.isEmpty else { throw StorageError("The active study cards are incomplete.") }
            let invalid = try db.query("""
                SELECT 1 FROM card c LEFT JOIN review r ON c.id=r.card
                GROUP BY c.id HAVING count(r.rep)<>c.reps OR coalesce(max(r.rep),0)<>c.reps LIMIT 1
                """)
            guard invalid.isEmpty else { throw StorageError("The review history is incomplete.") }
        }
    }

    private func encode<T: Encodable>(_ value: T) throws -> String {
        String(decoding: try JSONEncoder().encode(value), as: UTF8.self)
    }
}
