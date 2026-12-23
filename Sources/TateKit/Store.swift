import Foundation

public struct Entry: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var day: Day
    public var text: String
    public var tag: String?
    public var note: String?
    public var remind: Bool?
    public var series: UUID?

    public init(id: UUID = UUID(), day: Day, text: String, tag: String? = nil, note: String? = nil, remind: Bool? = nil, series: UUID? = nil) {
        self.id = id
        self.day = day
        self.text = text
        self.tag = tag
        self.note = note
        self.remind = remind
        self.series = series
    }
}

public struct Kit: Codable, Equatable, Identifiable, Sendable {
    public var id: UUID
    public var name: String
    public var items: String

    public init(id: UUID = UUID(), name: String, items: String) {
        self.id = id
        self.name = name
        self.items = items
    }
}

public struct Tag: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var name: String
    public var color: String
    public var symbol: String
    public var shared: Bool?

    public init(id: String = UUID().uuidString, name: String, color: String, symbol: String) {
        self.id = id
        self.name = name
        self.color = color
        self.symbol = symbol
    }
}

public struct Book: Codable, Equatable, Sendable {
    public static let current = 1
    public var version: Int
    public var entries: [Entry]
    public var tags: [Tag]?
    public var kits: [Kit]?

    public init(entries: [Entry] = [], tags: [Tag]? = nil, kits: [Kit]? = nil) {
        self.version = Book.current
        self.entries = entries
        self.tags = tags
        self.kits = kits
    }

    public func entries(on day: Day) -> [Entry] { entries.filter { $0.day == day } }

    @discardableResult
    public mutating func merge(_ more: [Entry]) -> Int {
        var seen = Set(entries.map { "\($0.day)|\($0.text)" })
        var added = 0
        for e in more where !e.text.isEmpty && seen.insert("\(e.day)|\(e.text)").inserted {
            entries.append(e)
            added += 1
        }
        return added
    }
}

public struct Store {
    public enum Problem: Error, Equatable {
        case unreadable
        case newer(Int)
    }

    public let folder: URL
    public var keep = 30
    var main: URL { folder.appendingPathComponent("book.json") }
    var snapshots: URL { folder.appendingPathComponent("snapshots", isDirectory: true) }

    public init(folder: URL) {
        self.folder = folder
    }

    public func load() throws -> (Book, restoredFrom: String?) {
        let fm = FileManager.default
        if !fm.fileExists(atPath: main.path) && snapshotNames().isEmpty { return (Book(), nil) }
        if let book = try read(main) { return (book, nil) }
        for name in snapshotNames().reversed() {
            if let book = try read(snapshots.appendingPathComponent(name)) {
                if fm.fileExists(atPath: main.path) {
                    let aside = folder.appendingPathComponent("damaged-\(name)")
                    try? fm.removeItem(at: aside)
                    try fm.moveItem(at: main, to: aside)
                }
                try write(book, to: main)
                return (book, name)
            }
        }
        throw Problem.unreadable
    }

    public func save(_ book: Book, today: Day) throws {
        try FileManager.default.createDirectory(at: snapshots, withIntermediateDirectories: true)
        try write(book, to: main)
        try write(book, to: snapshots.appendingPathComponent("\(today).json"))
        let names = snapshotNames()
        for old in names.dropLast(keep) {
            try? FileManager.default.removeItem(at: snapshots.appendingPathComponent(old))
        }
    }

    public func snapshotNames() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: snapshots.path)) ?? [])
            .filter { $0.hasSuffix(".json") && Day(String($0.dropLast(5))) != nil }
            .sorted()
    }

    public static let beforeRestore = "before-restore.json"

    public func restore(_ name: String, today: Day) throws -> Book {
        let home = name == Store.beforeRestore ? folder : snapshots
        guard let book = try read(home.appendingPathComponent(name)) else { throw Problem.unreadable }
        if let current = try? read(main) { try write(current, to: folder.appendingPathComponent(Store.beforeRestore)) }
        try save(book, today: today)
        return book
    }

    private func read(_ url: URL) throws -> Book? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        struct Head: Decodable { let version: Int }
        if let head = try? JSONDecoder().decode(Head.self, from: data), head.version > Book.current {
            throw Problem.newer(head.version)
        }
        return try? JSONDecoder().decode(Book.self, from: data)
    }

    private func write(_ book: Book, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(book).write(to: url, options: .atomic)
    }
}

public enum ShareCode {
    static let prefix = "TATE1:"
    public static let limit = 60

    public struct Parcel: Equatable, Sendable {
        public var entries: [Entry]
        public var tags: [Tag]

        public init(entries: [Entry], tags: [Tag] = []) {
            self.entries = entries
            self.tags = tags
        }
    }

    private struct Body: Codable {
        var e: [[String]]
        var t: [[String]]?
    }

    public static func make(_ entries: [Entry], tags: [Tag] = []) -> String {
        let rows = entries.sorted { $0.day < $1.day }.prefix(limit).map { e -> [String] in
            var row = [e.day.description, String(e.text.prefix(200)), e.tag ?? ""]
            if let note = e.note, !note.isEmpty { row.append(String(note.prefix(200))) }
            return row
        }
        let used = Set(rows.map { $0[2] })
        let marks = tags.filter { used.contains($0.id) }.map { [$0.id, $0.name, $0.color, $0.symbol] }
        let data = (try? JSONEncoder().encode(Body(e: Array(rows), t: marks.isEmpty ? nil : marks))) ?? Data()
        return prefix + data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func read(_ text: String) -> Parcel? {
        guard let range = text.range(of: prefix) else { return nil }
        var code = String(text[range.upperBound...].prefix { $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) })
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        code += String(repeating: "=", count: (4 - code.count % 4) % 4)
        guard let data = Data(base64Encoded: code),
              let body = try? JSONDecoder().decode(Body.self, from: data),
              !body.e.isEmpty, body.e.count <= limit, (body.t?.count ?? 0) <= limit else { return nil }
        let entries = body.e.compactMap { r -> Entry? in
            guard r.count == 3 || r.count == 4, let day = Day(r[0]), !r[1].isEmpty, r[1].count <= 200 else { return nil }
            return Entry(day: day, text: r[1], tag: r[2].isEmpty ? nil : r[2], note: r.count == 4 ? String(r[3].prefix(200)) : nil)
        }
        let tags = (body.t ?? []).compactMap { r -> Tag? in
            guard r.count == 4, !r[0].isEmpty, !r[1].isEmpty, r[1].count <= 20, r[2].count == 6, r[3].count <= 60 else { return nil }
            return Tag(id: r[0], name: r[1], color: r[2], symbol: r[3])
        }
        return entries.count == body.e.count ? Parcel(entries: entries, tags: tags) : nil
    }
}
