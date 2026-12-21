// From the repository root on macOS:
// swiftc HomieG2/{Assistant,Chats,Landmarks}.swift docs/main.swift -o /tmp/homie-demo && /tmp/homie-demo
import AppKit
import ImageIO

let scene = NSImage(contentsOfFile: "docs/westminster.jpg")!
let question = "Who built Big Ben, and when?"
let answer = "Charles Barry and Augustus Pugin designed the clock tower, which was completed in Westminster in 1859. George Mears cast Big Ben, the bell inside the tower, at Whitechapel Bell Foundry in 1858."
var chats = Chats()
for title in ["Train to Oxford", "London walks"] {
    chats.select(nil)
    chats.record(Turn(question: "", answer: ""), title: title)
}
let home = chats.home()
chats.select(nil)
chats.record(Turn(question: question, answer: answer), title: "Big Ben")
var reader = chats.current!.reader
var frames: [(String, String, String, Double)] = [
    (home, "HOME", "Hold the ring to ask a question", 2.5),
    ("Listening", "HOLD", "“\(question)”", 3.2),
    ("Thinking", "RELEASE", "Send the question", 1.4)
]
while reader.top > 0 {
    frames.append((reader.visible, "SLIDE UP", "Review the question", 3.0))
    precondition(reader.navigate("scrollUp"))
}
precondition(reader.visible.hasPrefix("(1) You:"))
while true {
    let text = reader.visible
    guard reader.navigate("scrollDown") else { break }
    frames.append((text, "SLIDE DOWN", "Read more", 3.5))
}
frames.append((reader.visible, "DOUBLE TAP", "Go home", 3.5))
frames.append((chats.home(), "HOME", "Tap to resume the saved chat", 3.0))
let url = URL(fileURLWithPath: "docs/big-ben.gif")
let gif = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, frames.count, nil)!
CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)

for (screen, gesture, caption, delay) in frames {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1080, pixelsHigh: 816,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    NSColor(srgbRed: 0.025, green: 0.055, blue: 0.11, alpha: 1).setFill()
    NSRect(x: 0, y: 0, width: 1080, height: 816).fill()
    scene.draw(in: NSRect(x: 0, y: 96, width: 1080, height: 720))
    let green = NSColor(srgbRed: 0.39, green: 1, blue: 0.52, alpha: 1)
    let rows = screen.components(separatedBy: "\n")
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 6
    shadow.shadowColor = .black
    shadow.shadowOffset = .zero
    for (i, row) in rows.enumerated() {
        let text = NSAttributedString(string: row, attributes: [
            .font: NSFont.monospacedSystemFont(ofSize: 38, weight: .medium),
            .foregroundColor: green, .shadow: shadow])
        precondition(text.size().width < 700)
        let single = rows.count == 1
        text.draw(at: NSPoint(x: single ? 540 - text.size().width / 2 : 137,
                              y: single ? 435 : 651 - CGFloat(i * 55)))
    }
    let label = NSAttributedString(string: gesture, attributes: [
        .font: NSFont.systemFont(ofSize: 21, weight: .bold), .kern: 1.6, .foregroundColor: green])
    label.draw(at: NSPoint(x: 38, y: 35))
    let message = NSAttributedString(string: caption, attributes: [
        .font: NSFont.systemFont(ofSize: 32, weight: .medium), .foregroundColor: NSColor.white])
    message.draw(at: NSPoint(x: 72 + label.size().width, y: 29))
    NSGraphicsContext.restoreGraphicsState()
    CGImageDestinationAddImage(gif, bitmap.cgImage!, [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
}
precondition(CGImageDestinationFinalize(gif))
