for n in 0...70 {
    let words = (0..<n).map { String(repeating: "w", count: 21) + String($0) }
    let text = words.joined(separator: " ")
    var r = ChatReader(turns: [Turn(question: "", answer: text)], bookmark: 0)
    let lines = n == 0 ? [] : GlassText.lines("(1) Bot: " + text)
    precondition(r.isEmpty == (n == 0) && r.top == 0)
    var pages = [String]()
    repeat {
        precondition(!r.navigate("click") && !r.navigate("doubleClick"))
        precondition(r.top == pages.count * 5)
        precondition(r.visible == lines.dropFirst(r.top).prefix(5).joined(separator: "\n"))
        pages.append(r.visible)
    } while r.navigate("scrollDown")
    precondition(!r.navigate("scrollDown"))
    for page in pages.dropLast().reversed() {
        precondition(r.navigate("scrollUp") && r.visible == page)
    }
    precondition(r.top == 0 && !r.navigate("scrollUp"))
}
let turns = [Turn(question: "A", answer: "B"), Turn(question: "C", answer: "D")]
var chat = ChatReader(turns: turns, bookmark: 0)
let first = "(1) You: A\n\n(2) Bot: B\n\n(3) You: C"
precondition(chat.visible == first)
precondition(chat.navigate("scrollDown") && chat.visible == "(4) Bot: D")
precondition(chat.navigate("scrollUp") && chat.visible == first)
print("Full-page swipes, partial final pages and message boundaries passed")
