// From the repository root on macOS:
// swiftc HomieG2/{Assistant,Chats,Landmarks}.swift docs/main.swift -o /tmp/homie-demo && /tmp/homie-demo
import AppKit
import ImageIO

let scene = NSImage(contentsOfFile: "docs/westminster.jpg")!
let question = "I’m looking west at a clock tower about 300 metres away. What’s it called, and who built it?"
let answer = "Likely Elizabeth Tower, home of Big Ben. Grissell and Peto built up to the clock faces. John Jay built the dials and roof."
var chats = Chats()
for title in ["Train times", "Coffee shops"] {
    chats.select(nil)
    chats.record(Turn(question: "", answer: ""), title: title)
}
let home = chats.home()
chats.select(nil)
chats.record(Turn(question: question, answer: answer), title: "Elizabeth Tower")
var reader = chats.current!.reader
let reply = reader.visible
precondition(reader.navigate("scrollUp"))
let transcript = reader.visible
precondition(reader.navigate("scrollDown") && reader.visible == reply && !reader.navigate("scrollDown"))

let frames: [(String, String, String, Double)] = [
    (home, "HOLD", "Start a new chat with the ring", 2.4),
    ("Listening", "SPEAK", "Describe the landmark, direction and distance", 5.5),
    ("Thinking", "RELEASE", "Send the question", 1.4),
    ("Checking map", "LOCATION", "Your iPhone checks your position and Apple Maps", 3.2),
    ("Searching", "WEB", "Check public sources for the builders", 2.3),
    (reply, "ANSWER", "Read the answer in the lenses", 7.0),
    (transcript, "SLIDE UP", "Review your question", 3.8),
    (reply, "SLIDE DOWN", "Return to the answer", 4.2),
    (chats.home(), "DOUBLE TAP", "Return Home with the chat saved", 2.4)
]

func color(_ rgb: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16)/255, green: CGFloat((rgb >> 8) & 255)/255,
            blue: CGFloat(rgb & 255)/255, alpha: alpha)
}
let green = color(0x74ff98)
func label(_ text: String, _ font: NSFont, _ ink: NSColor, spacing: CGFloat = 0) -> NSAttributedString {
    NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink, .kern: spacing])
}

// Draw the frame once per side in a top-left coordinate system. The inner
// outline is also the clipping path for the simulated binocular display.
func lens() -> NSBezierPath {
    let path = NSBezierPath()
    path.move(to: NSPoint(x: 55, y: 407))
    path.curve(to: NSPoint(x: 107, y: 351), controlPoint1: NSPoint(x: 52, y: 370), controlPoint2: NSPoint(x: 69, y: 356))
    path.curve(to: NSPoint(x: 442, y: 349), controlPoint1: NSPoint(x: 210, y: 334), controlPoint2: NSPoint(x: 356, y: 335))
    path.curve(to: NSPoint(x: 494, y: 421), controlPoint1: NSPoint(x: 488, y: 356), controlPoint2: NSPoint(x: 504, y: 374))
    path.curve(to: NSPoint(x: 402, y: 602), controlPoint1: NSPoint(x: 459, y: 554), controlPoint2: NSPoint(x: 451, y: 591))
    path.curve(to: NSPoint(x: 151, y: 602), controlPoint1: NSPoint(x: 350, y: 615), controlPoint2: NSPoint(x: 211, y: 616))
    path.curve(to: NSPoint(x: 55, y: 407), controlPoint1: NSPoint(x: 89, y: 588), controlPoint2: NSPoint(x: 75, y: 552))
    path.close()
    return path
}

func stroke(_ path: NSBezierPath, _ width: CGFloat, _ ink: NSColor) {
    path.lineWidth = width
    ink.setStroke()
    path.stroke()
}

func drawGlasses(_ screen: String) {
    let bridge = NSBezierPath()
    bridge.move(to: NSPoint(x: 471, y: 361))
    bridge.curve(to: NSPoint(x: 609, y: 361), controlPoint1: NSPoint(x: 507, y: 389), controlPoint2: NSPoint(x: 573, y: 389))
    for (width, ink) in [(36, 0xa9b2bd), (34, 0x12171d), (27, 0x343e49), (23, 0x161b22)] {
        stroke(bridge, CGFloat(width), color(ink))
    }
    for side in 0...1 {
        NSGraphicsContext.saveGraphicsState()
        let ctx = NSGraphicsContext.current!.cgContext
        if side == 1 { ctx.translateBy(x: 1080, y: 0); ctx.scaleBy(x: -1, y: 1) }
        let hinge = NSBezierPath(roundedRect: NSRect(x: 14, y: 353, width: 105, height: 71), xRadius: 17, yRadius: 17)
        NSGradient(colors: [color(0x8190a0), color(0x202937), color(0x080c10)])!.draw(in: hinge, angle: 90)
        let inset = NSBezierPath(roundedRect: NSRect(x: 19, y: 373, width: 29, height: 24), xRadius: 5, yRadius: 5)
        color(0x485261).setFill()
        inset.fill()
        stroke(inset, 1, color(0x8992a1))
        let pad = NSBezierPath(roundedRect: NSRect(x: 471, y: 464, width: 28, height: 82), xRadius: 14, yRadius: 14)
        let tilt = AffineTransform(translationByX: 485, byY: 505)
        var transform = tilt
        transform.rotate(byDegrees: 18)
        transform.translate(x: -485, y: -505)
        pad.transform(using: transform)
        color(0xadbfd1, 0.35).setFill()
        pad.fill()
        stroke(pad, 2, color(0xc9d3e2, 0.62))
        let rim = lens()
        stroke(rim, 32, color(0x050815, 0.42))
        stroke(rim, 28, color(0xa5b0bb))
        stroke(rim, 26, color(0x060912))
        stroke(rim, 22, color(0x434d5c))
        stroke(rim, 18, color(0x131923))
        stroke(rim, 7, color(0x090e17))
        stroke(rim, 2, color(0x647181))
        rim.addClip()
        NSGradient(colors: [color(0x22394f, 0.6), color(0x03121c, 0.92), color(0x020d17, 0.88)])!.draw(in: rim, angle: 80)
        if side == 1 { ctx.translateBy(x: 1080, y: 0); ctx.scaleBy(x: -1, y: 1) }
        let rows = screen.components(separatedBy: "\n")
        precondition(rows.count <= 5)
        let center: CGFloat = side == 0 ? 272 : 808
        for (index, row) in rows.enumerated() {
            let single = rows.count == 1
            let line = label(row, .systemFont(ofSize: single ? 32 : 24, weight: .medium), green)
            precondition(line.size().width < 360, row)
            let x = single ? center - line.size().width/2 : center - 168
            line.draw(at: NSPoint(x: x, y: single ? 451 : 385 + CGFloat(index)*35))
        }
        NSGraphicsContext.restoreGraphicsState()
    }
}

let url = URL(fileURLWithPath: "docs/big-ben.gif")
let gif = CGImageDestinationCreateWithURL(url as CFURL, "com.compuserve.gif" as CFString, frames.count, nil)!
CGImageDestinationSetProperties(gif, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)

for (index, frame) in frames.enumerated() {
    let (screen, gesture, caption, delay) = frame
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1350, pixelsHigh: 975,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext
    ctx.translateBy(x: 0, y: 975)
    ctx.scaleBy(x: 1.25, y: -1.25)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    color(0x070f20).setFill()
    NSRect(x: 0, y: 0, width: 1080, height: 780).fill()
    scene.draw(in: NSRect(x: 0, y: -10, width: 1080, height: 720), from: .zero, operation: .copy, fraction: 1, respectFlipped: true, hints: nil)
    let icon = NSImage(systemSymbolName: "location.fill", accessibilityDescription: nil)!
    let symbol = icon.withSymbolConfiguration(.init(paletteColors: [green]))!
    symbol.draw(in: NSRect(x: 54, y: 45, width: 23, height: 23), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
    label("LOCATION ON", .systemFont(ofSize: 18, weight: .bold), green, spacing: 2).draw(at: NSPoint(x: 88, y: 46))
    let spoken = question.replacingOccurrences(of: "tower about", with: "tower\nabout")
        .replacingOccurrences(of: "away. What", with: "away.\nWhat")
    let quote = label("“" + spoken + "”", .systemFont(ofSize: 39, weight: .semibold), .white)
    quote.draw(with: NSRect(x: 52, y: 87, width: 762, height: 211), options: [.usesLineFragmentOrigin, .usesFontLeading])
    drawGlasses(screen)
    color(0x070f20).setFill()
    NSRect(x: 0, y: 680, width: 1080, height: 100).fill()
    let action = label(gesture, .systemFont(ofSize: 20, weight: .bold), green, spacing: 1)
    action.draw(at: NSPoint(x: 46, y: 716))
    let note = label(caption, .systemFont(ofSize: 27, weight: .medium), .white)
    note.draw(at: NSPoint(x: 74 + action.size().width, y: 711))
    for step in frames.indices {
        (step <= index ? green : color(0x263650)).setFill()
        NSRect(x: CGFloat(step)*120, y: 775, width: 117, height: 5).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    CGImageDestinationAddImage(gif, bitmap.cgImage!, [
        kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: delay]] as CFDictionary)
}
precondition(CGImageDestinationFinalize(gif))
