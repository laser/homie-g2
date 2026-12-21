import Foundation

struct SourceLink: Codable {
    let title: String
    let url: URL
}

struct Turn: Codable {
    let question: String
    let answer: String
    let sources: [SourceLink]?

    init(question: String, answer: String, sources: [SourceLink]? = nil) {
        self.question = question
        self.answer = answer
        self.sources = sources
    }
}

struct Chat: Codable {
    let id: UUID
    let title: String
    private(set) var turns: [Turn] = []
    private var page = 0
    private var topLine: Int?
    private var transcriptLine: Int?
    var pageStart: Int?

    init(id: UUID, title: String) {
        self.id = id
        self.title = title
    }

    mutating func append(_ turn: Turn) {
        turns.append(turn)
        page = 0
        topLine = nil
        transcriptLine = nil
        pageStart = nil
    }

    var reader: ChatReader {
        // Previous line bookmarks included the removed one-line start marker.
        let saved = pageStart ?? transcriptLine.map { max(1, $0) - 1 }
        return ChatReader(turns: turns, bookmark: saved, legacyLine: saved == nil ? topLine : nil, legacyPage: page)
    }
}

struct Chats: Codable {
    private(set) var items: [Chat] = []
    private(set) var selected: UUID?
    var current: Chat? { items.first { $0.id == selected } }
    var index: Int { items.firstIndex { $0.id == selected }.map { $0 + 1 } ?? 0 }

    mutating func select(_ id: UUID?) {
        selected = items.first { $0.id == id }?.id
    }

    mutating func focusHome() {
        if current == nil { selected = items.first?.id }
    }

    mutating func step(_ delta: Int) {
        guard !items.isEmpty else { return }
        focusHome()
        let next = (index - 1 + delta + items.count) % items.count
        selected = items[next].id
    }

    mutating func record(_ turn: Turn, title: String) {
        var chat = current ?? Chat(id: UUID(), title: title)
        chat.append(turn)
        items.removeAll { $0.id == chat.id }
        items.insert(chat, at: 0)
        selected = chat.id
    }

    mutating func bookmark(_ line: Int) {
        if let i = items.firstIndex(where: { $0.id == selected }) { items[i].pageStart = line }
    }

    mutating func delete(_ id: UUID) {
        items.removeAll { $0.id == id }
        if selected == id { selected = nil }
    }
}

extension Chats {
    func home() -> String {
        let total = items.count
        let cursor = max(0, index - 1)
        let start = max(0, min(cursor - 1, total - 3))
        let heading = total == 0 ? "Home" : "Home            \(cursor + 1)/\(total)"
        var rows = [heading]
        for i in start..<(start + 3) {
            guard i < total else {
                rows.append(total == 0 && i == 1 ? "       No chats yet" : "")
                continue
            }
            let title = items[i].title
            let label = title.count > 24 ? String(title.prefix(23)) + "…" : title
            rows.append((i == cursor ? "> " : "  ") + label)
        }
        rows.append("Hold for new chat   2x quiet")
        return rows.joined(separator: "\n")
    }

    static func file() throws -> URL {
        let fm = FileManager.default
        var folder = try fm.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                appropriateFor: nil, create: true).appendingPathComponent("PrivateChats")
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        return folder.appendingPathComponent("chats.json")
    }

    static func load(from url: URL) throws -> Chats {
        do { return try JSONDecoder().decode(Chats.self, from: Data(contentsOf: url)) }
        catch CocoaError.fileReadNoSuchFile { return Chats() }
    }

    func save(to url: URL) throws {
        try JSONEncoder().encode(self).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}

struct QuietScreen {
    private(set) var active = false
    private(set) var deadline: TimeInterval = 0
    static let delay: TimeInterval = 60

    mutating func activity(at now: TimeInterval) {
        deadline = now + Self.delay
    }

    mutating func enter() { active = true }

    mutating func check(at now: TimeInterval, busy: Bool) -> Bool {
        guard !active, !busy, now >= deadline else { return false }
        enter()
        return true
    }

    mutating func wake(_ action: String, at now: TimeInterval) -> Bool {
        guard active, action == "click" || action == "doubleClick" else { return false }
        active = false
        activity(at: now)
        return true
    }
}

enum QuietClock {
    static func text(at date: Date, calendar: Calendar = .autoupdatingCurrent) -> String {
        let hour = calendar.component(.hour, from: date) % 12
        let minute = calendar.component(.minute, from: date)
        return String(format: "%d:%02d", hour == 0 ? 12 : hour, minute)
    }

    static func battery(left: Int?, right: Int?, ring: Int?) -> String {
        var parts: [String] = []
        if let left, let right { parts.append("G \(min(left, right))%") }
        else if let left { parts.append("L \(left)%") }
        else if let right { parts.append("R \(right)%") }
        if let ring { parts.append("R1 \(ring)%") }
        return parts.isEmpty ? " " : parts.joined(separator: "  ")
    }
}
