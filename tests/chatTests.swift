import Foundation

@main struct ChatTests {
    static func main() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: url) }
        var chats = try Chats.load(from: url)
        precondition(chats.home().hasPrefix("Home"))
        chats.step(1)
        precondition(chats.current == nil && chats.home().contains("No chats yet"))
        let first = Turn(question: "List states", answer: String(repeating: "North Dakota ", count: 30))
        chats.record(first, title: "US states")
        let id = chats.selected
        chats.bookmark(2)
        chats.step(1)
        precondition(chats.selected == id)
        chats.select(nil)
        precondition(chats.current == nil)
        chats.record(Turn(question: "Where?", answer: "Paris"), title: "France")
        let other = chats.selected!
        chats.step(1)
        precondition(chats.selected == id && chats.current!.reader.page == 2)
        try chats.save(to: url)
        chats = try Chats.load(from: url)
        precondition(chats.current!.reader.page == 2 && chats.current!.turns.count == 1)
        chats.record(Turn(question: "Next?", answer: "More"), title: "Ignored")
        precondition(chats.current!.title == "US states" && chats.current!.turns.count == 2 && chats.current!.page == 0)
        chats.step(1)
        precondition(chats.current!.turns.count == 1 && chats.current!.turns.first!.answer == "Paris")
        chats.delete(other)
        precondition(chats.current == nil && chats.items.count == 1)
        for i in 0..<10 {
            chats.select(nil)
            chats.record(first, title: String(repeating: "A", count: 45) + String(i))
        }
        for _ in 0..<chats.items.count {
            let lines = chats.home().components(separatedBy: "\n")
            precondition(lines.count == 5 && lines.allSatisfy { $0.count <= 28 })
            precondition(lines.filter { $0.hasPrefix("> ") }.count == 1)
            chats.step(1)
        }
        precondition(chats.index == 1)
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        for (minute, expected) in [(0,"12:00"), (65,"1:05"), (719,"11:59"), (720,"12:00"), (780,"1:00"), (1439,"11:59"), (1440,"12:00")] {
            precondition(QuietClock.text(at: Date(timeIntervalSince1970: Double(minute * 60)), calendar: calendar) == expected)
        }
        precondition(QuietClock.battery(left: nil, right: nil, ring: nil) == " ")
        precondition(QuietClock.battery(left: 82, right: 74, ring: 100) == "G 74%  R1 100%")
        precondition(QuietClock.battery(left: nil, right: 0, ring: nil) == "R 0%")
        precondition(QuietClock.battery(left: nil, right: nil, ring: 88) == "R1 88%")
        print("Clock and optional battery formatting passed")
        var quiet = QuietScreen()
        quiet.activity(at: 0)
        precondition(!quiet.check(at: 59.99, busy: false))
        quiet.activity(at: 50)
        precondition(!quiet.check(at: 60, busy: false))
        precondition(!quiet.check(at: 110, busy: true))
        precondition(quiet.check(at: 110, busy: false))
        for ignored in ["scrollDown", "scrollUp", "longPress", "longPressRelease"] {
            precondition(!quiet.wake(ignored, at: 111) && quiet.active)
        }
        precondition(quiet.wake("click", at: 115) && !quiet.active)
        precondition(!quiet.check(at: 174, busy: false))
        quiet.enter()
        precondition(quiet.wake("doubleClick", at: 175) && !quiet.active)
        precondition(quiet.check(at: 235, busy: false))
        print("Quiet timeout, manual entry, gesture filtering and wake passed")
        print("Chat navigation, isolation, bookmarks and persistence passed")
    }
}
