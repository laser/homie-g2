import Foundation

struct InputLock {
    enum Decision { case forward, ignore, wait, changed }
    static let interval: TimeInterval = 1.2
    private(set) var locked: Bool
    private var firstPair: TimeInterval?
    private var ignoreUntil: TimeInterval = 0

    init(locked: Bool = false) { self.locked = locked }

    mutating func cancelPending() { firstPair = nil }

    mutating func toggle(at now: TimeInterval) {
        cancelPending()
        locked.toggle()
        // Swallow trailing taps without starting the next gesture.
        ignoreUntil = now + 0.35
    }

    mutating func finishPair() -> Bool {
        defer { cancelPending() }
        return firstPair != nil && !locked
    }

    mutating func handle(_ action: String, source: String?, at now: TimeInterval, idle: Bool) -> Decision {
        guard now >= ignoreUntil else { return .ignore }
        guard idle, action == "doubleClick", source == "ring" else {
            cancelPending()
            return locked ? .ignore : .forward
        }
        if let firstPair, now - firstPair <= Self.interval {
            toggle(at: now)
            return .changed
        }
        firstPair = now
        return .wait
    }
}

struct RingRecording {
    static let seconds = 90
    static let capacity = seconds * 32_000
    private(set) var data = Data()
    private(set) var hasSignal = false
    var usable: Bool { hasSignal && data.count >= 6400 }

    mutating func capture(_ bytes: Data) -> Bool {
        let packet = bytes.prefix(Self.capacity - data.count)
        if !hasSignal { hasSignal = packet.contains { $0 != 0 } }
        data.append(packet)
        return data.count == Self.capacity
    }
}

struct DisplayPosition: Equatable {
    private(set) var x = 80
    private(set) var y = 48

    mutating func move(_ dx: Int, _ dy: Int) {
        x = min(160, max(0, x + dx))
        y = min(96, max(0, y + dy))
    }

    static func load(_ defaults: UserDefaults = .standard) -> Self {
        var position = Self()
        if let xy = defaults.array(forKey: "displayOrigin") as? [Int], xy.count == 2,
           (0...160).contains(xy[0]), (0...96).contains(xy[1]) {
            position.x = xy[0]
            position.y = xy[1]
        }
        return position
    }

    func save(_ defaults: UserDefaults = .standard) {
        defaults.set([x,y], forKey: "displayOrigin")
    }

    func layout(content: String, preview: Bool, clock: String = " ", battery: String = " ") -> [String: Any] {
        let text: [String: Any] = ["containerId": 1, "containerName": "gesture",
            "xPosition": x, "yPosition": y, "width": 416, "height": 192,
            "borderWidth": preview ? 2 : 0, "borderColor": 15,
            "content": content, "isEventCapture": false]
        let status: [String: Any] = ["containerId": 2, "containerName": "status",
            "xPosition": 486, "yPosition": 0, "width": 90, "height": 40,
            "content": clock, "isEventCapture": false]
        let charge: [String: Any] = ["containerId": 3, "containerName": "charge",
            "xPosition": 268, "yPosition": 0, "width": 214, "height": 40,
            "content": battery, "isEventCapture": false]
        // Always place the lock outside the movable reading area and fixed Quiet indicators.
        let lock: [String: Any] = ["containerId": 4, "containerName": "lock",
            "xPosition": 0, "yPosition": y >= 40 ? 0 : 248, "width": 120, "height": 40,
            "content": " ", "isEventCapture": false]
        // The glasses can bounce the capture box before iOS receives a swipe.
        // Keep it empty even when locked so the ring can still unlock the page.
        let input: [String: Any] = ["containerId": 5, "containerName": "input",
            "xPosition": 128, "yPosition": y >= 40 ? 0 : 248, "width": 120, "height": 40,
            "content": " ", "isEventCapture": true]
        return ["textObjects": [text, status, charge, lock, input]]
    }
}

struct DisplayRecovery {
    private(set) var wanted = false
    private var retries = 0

    mutating func open() {
        wanted = true
        retries = 0
    }

    mutating func close() { self = Self() }

    // The old page lease can survive for several seconds after a disconnect.
    mutating func retryDelay() -> TimeInterval? {
        let delays: [TimeInterval] = [2, 5, 10, 20]
        guard wanted, retries < delays.count else { return nil }
        defer { retries += 1 }
        return delays[retries]
    }
}

#if os(iOS)
import UIKit

final class PositionController: UIViewController {
    var position = DisplayPosition()
    var onMove: ((DisplayPosition) -> Void)?
    var onFinish: (() -> Void)?
    private let field = UIView()
    private let box = UIView()
    private let offsets = UILabel()
    private var arrows = [(UIButton, Int, Int)]()

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Display position"
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        view.backgroundColor = .systemBackground
        let help = UILabel()
        help.text = "Use the arrows to move the outline on your glasses. Changes are saved automatically. The Quiet clock stays in place."
        help.font = .preferredFont(forTextStyle: .body)
        help.numberOfLines = 0
        field.backgroundColor = .secondarySystemBackground
        field.layer.cornerRadius = 8
        box.layer.borderColor = UIColor.systemGreen.cgColor
        box.layer.borderWidth = 2
        box.backgroundColor = .systemGreen.withAlphaComponent(0.08)
        field.addSubview(box)
        offsets.textAlignment = .center
        offsets.font = .monospacedDigitSystemFont(ofSize: 16, weight: .medium)
        func arrow(_ name: String, _ x: Int, _ y: Int) -> UIButton {
            var config = UIButton.Configuration.tinted()
            config.image = UIImage(systemName: "arrow." + name)
            let button = UIButton(configuration: config, primaryAction: UIAction { [weak self] _ in
                self?.position.move(x, y)
                self?.update()
            })
            button.accessibilityLabel = "Move " + name
            arrows.append((button, x, y))
            return button
        }
        let center = UIButton(configuration: .filled(), primaryAction: UIAction(title: "Center") { [weak self] _ in
            self?.position = DisplayPosition()
            self?.update()
        })
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 8
        for row in [[UIView(), arrow("up", 0, -8), UIView()],
                    [arrow("left", -8, 0), center, arrow("right", 8, 0)],
                    [UIView(), arrow("down", 0, 8), UIView()]] {
            let line = UIStackView(arrangedSubviews: row)
            line.distribution = .fillEqually
            line.spacing = 8
            line.heightAnchor.constraint(greaterThanOrEqualToConstant: 52).isActive = true
            grid.addArrangedSubview(line)
        }
        let scroll = UIScrollView()
        view.addSubview(scroll)
        let stack = UIStackView(arrangedSubviews: [help, field, offsets, grid])
        stack.axis = .vertical
        stack.spacing = 20
        scroll.addSubview(stack)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 20),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -20),
            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor, constant: -24),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -48),
            field.heightAnchor.constraint(equalTo: field.widthAnchor, multiplier: 0.5)
        ])
        update()
    }

    private func update() {
        offsets.text = String(format: "X %+d    Y %+d", position.x - 80, position.y - 48)
        for (button, dx, dy) in arrows {
            var next = position
            next.move(dx, dy)
            button.isEnabled = next != position
        }
        view.setNeedsLayout()
        onMove?(position)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let scale = field.bounds.width / 576
        box.frame = CGRect(x: CGFloat(position.x)*scale, y: CGFloat(position.y)*scale,
                           width: 416*scale, height: 192*scale)
    }

    @objc private func done() { navigationController?.popViewController(animated: true) }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isMovingFromParent || navigationController == nil { onFinish?() }
    }
}
#endif
