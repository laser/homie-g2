import Foundation

@main struct ControlTests {
    static func main() {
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
            precondition(boxes[1]["xPosition"] as? Int == 486 && boxes[1]["yPosition"] as? Int == 0)
            precondition(boxes[2]["xPosition"] as? Int == 268 && boxes[2]["yPosition"] as? Int == 0)
        }
        print("Recording capacity, recovery retries and display positioning passed")
    }
}
