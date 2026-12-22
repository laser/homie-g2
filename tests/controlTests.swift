import Foundation

@main struct ControlTests {
    static func main() {
        var lock = InputLock()
        func gesture(_ action: String, _ time: Double, _ source: String = "ring", idle: Bool = true) -> InputLock.Decision {
            lock.handle(action, source: source, at: time, idle: idle)
        }
        precondition(gesture("doubleClick", 1) == .wait && lock.finishPair())
        precondition(gesture("doubleClick", 3) == .wait)
        precondition(gesture("doubleClick", 3.7) == .changed && lock.locked)
        for source in ["ring", "left", "right"] {
            for action in ["click", "scrollUp", "scrollDown", "longPress", "longPressRelease"] {
                precondition(gesture(action, 5, source) == .ignore)
            }
        }
        precondition(gesture("doubleClick", 6, "left") == .ignore)
        precondition(gesture("doubleClick", 7) == .wait && !lock.finishPair())
        precondition(gesture("doubleClick", 9) == .wait)
        precondition(gesture("doubleClick", 11) == .wait && lock.locked)
        precondition(gesture("click", 11.1) == .ignore)
        precondition(gesture("doubleClick", 11.5) == .wait && lock.locked)
        precondition(gesture("doubleClick", 12.2) == .changed && !lock.locked)
        precondition(gesture("click", 12.3) == .ignore)
        precondition(gesture("longPress", 13) == .forward)
        precondition(gesture("doubleClick", 14, idle: false) == .forward)
        precondition(gesture("doubleClick", 15) == .wait)
        lock.cancelPending()
        precondition(!lock.finishPair() && !lock.locked)
        print("Lock, unlock, accidental touches, timing and cancellation passed")
        var audio = RingRecording()
        let second = Data(repeating: 1, count: 32_000)
        for _ in 1..<RingRecording.seconds { precondition(!audio.capture(second)) }
        precondition(audio.usable && audio.data.count == 89 * 32_000)
        precondition(audio.capture(second + second) && audio.data.count == 90 * 32_000)
        var silence = RingRecording()
        _ = silence.capture(Data(repeating: 0, count: 32_000))
        precondition(!silence.usable)
        var recovery = DisplayRecovery()
        precondition(recovery.retryDelay() == nil)
        recovery.open()
        for seconds in [2,5,10,20] { precondition(recovery.retryDelay() == Double(seconds)) }
        precondition(recovery.retryDelay() == nil)
        recovery.open()
        precondition(recovery.retryDelay() == 2)
        recovery.close()
        precondition(!recovery.wanted && recovery.retryDelay() == nil)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var position = DisplayPosition.load(defaults)
        precondition(position.x == 80 && position.y == 48)
        position.move(-200, -200)
        precondition(position.x == 0 && position.y == 0)
        position.move(300, 300)
        precondition(position.x == 160 && position.y == 96)
        position.save(defaults)
        precondition(DisplayPosition.load(defaults) == position)
        for preview in [true, false] {
            let layout = position.layout(content: "test", preview: preview)
            let boxes = layout["textObjects"] as! [[String: Any]]
            precondition(boxes[0]["borderWidth"] as? Int == (preview ? 2 : 0))
            precondition(boxes[0]["xPosition"] as? Int == 160 && boxes[0]["yPosition"] as? Int == 96)
            precondition(boxes[3]["yPosition"] as? Int == 0)
            var high = position
            high.move(0, -96)
            let moved = high.layout(content: "test", preview: preview)["textObjects"] as! [[String: Any]]
            for layout in [boxes, moved] {
                let capture = layout.filter { $0["isEventCapture"] as? Bool == true }
                precondition(capture.count == 1 && capture[0]["content"] as? String == " ")
                precondition(capture[0]["containerId"] as? Int == 5)
                precondition(layout[0]["content"] as? String == "test")
            }
            precondition(moved[3]["yPosition"] as? Int == 248)
            precondition(boxes[1]["xPosition"] as? Int == 486 && boxes[1]["yPosition"] as? Int == 0)
            precondition(boxes[2]["xPosition"] as? Int == 268 && boxes[2]["yPosition"] as? Int == 0)
        }
        print("Recording capacity, recovery retries and display positioning passed")
    }
}
