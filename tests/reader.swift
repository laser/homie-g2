for n in 0...70 {
    let words = (0..<n).map { String(repeating: "w", count: 21) + String($0) }
    var r = AnswerReader(words.joined(separator: " "))
    precondition(r.isEmpty == (n == 0))
    precondition(r.count == (n+3)/4)
    for i in 0..<r.count {
        precondition(r.page == i)
        let body = words.dropFirst(i*4).prefix(4).joined(separator: "\n")
        precondition(r.visible == (r.count > 1 ? "\(i+1)/\(r.count)\n" : "") + body)
        if i+1 < r.count {
            precondition(!r.navigate("doubleClick"))
            precondition(r.navigate("click"))
        }
    }
    let last = r.visible
    precondition(!r.navigate("doubleClick") && r.visible == last)
    let multi = r.count > 1
    precondition(r.navigate("click") == multi)
    precondition(r.page == 0)
    precondition(r.navigate("scrollUp") == multi)
    precondition(r.visible == last)
    precondition(r.navigate("scrollDown") == multi && r.page == 0)
}
print("71 manual paging cases passed")
