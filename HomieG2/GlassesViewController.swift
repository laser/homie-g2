// Adapted from Even Realities Enterprise SDK example for Homie G2. See SDK-LICENSE and SDK-NOTICE.
import UIKit
import CoreLocation
import CoreBluetooth
import UniformTypeIdentifiers
import EvenDevicesSDK

/// UI observations never grant authorization; Kotlin/Swift selects the exact SN proof.
final class GlassesViewController: UIViewController, UIDocumentPickerDelegate, CBCentralManagerDelegate {
    private let pairedRightName = Bundle.main.object(forInfoDictionaryKey: "G2_RIGHT_NAME") as? String ?? ""
    private var proposedRight: UUID?
    private var pendingRight: (serial: String, id: UUID)?
    private lazy var connectButton = button("Connect selected SN", #selector(connectSelected))
    private let displayTest = ProcessInfo.processInfo.arguments.contains("--display-test")
    private let localOnlyKey = AppStorageKeys.localOnly
    private var reconnectOnLaunch = false
    private var recovery = DisplayRecovery()
    private var pendingOpen: DispatchWorkItem?
    private var opening = false
    private var wantsPage: Bool { recovery.wanted }
    private var scanEpoch = 0
    private var diagnosticCentral: CBCentralManager?
    private var sawOtherPair = false
    private var sdk: EvenDevicesG2SDK?
    private var importedLicense: Data?
    private var candidates: [String: [G2Side: UUID]] = [:]
    // Epoch is advanced before retiring an owner, whose callbacks can be synchronous.
    private var ownerEpoch: UInt64 = 0
    private var readyOwner: (sn: String, session: UInt64)?
    private enum MicState { case idle, starting, listening, stopping, awaitingRelease }
    private var mic: MicState = .idle
    private var holding = false
    private var micEpoch = 0
    private var lastHeartbeat: TimeInterval?
    private var backgroundSince: TimeInterval?
    private var micTask: UIBackgroundTaskIdentifier = .invalid
    private lazy var gptButton = button("Enable GPT", #selector(toggleGPT))
    private var inference = InferenceSettings.load()
    private let locationLookup = LocationLookup()
    private lazy var locationButton = button("Location", #selector(editLocation))
    private let webButton = UIButton(type: .system)
    private lazy var sourcesButton = button("Sources", #selector(showSources))
    private let effortButton = UIButton(type: .system)
    private var gpt = false
    private var recording = RingRecording()
    private var reachedLimit = false
    private var submitOnStop = false
    private var request: Task<Void, Never>?
    private var chats = Chats()
    private var chatFile: URL?
    private var atHome = true
    private var reader = ChatReader()
    private var displayRevision = 0
    private var demo = ProcessInfo.processInfo.arguments.contains("--page-test")
    private var pcmBytes = 0
    private var gestureCount = 0
    private var pageGeneration = 0
    private var queuedText: String?
    private var sendingText = false
    private var quiet = QuietScreen()
    private var inputLock = InputLock(locked: UserDefaults.standard.bool(forKey: "inputsLocked"))
    private var pendingPair: DispatchWorkItem?
    private var lockShown = " "
    private lazy var lockButton = button("Lock inputs", #selector(toggleInputLock))
    private var lastScreen = ""
    private var position = DisplayPosition.load()
    private var adjusting = false
    private var layoutPending = false
    private lazy var alignButton = button("Position", #selector(adjustPosition))
    private let batteries = BatteryReader()
    private var clockTimer: DispatchWorkItem?
    private var clockShown = " "
    private var batteryShown = " "
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private lazy var displayButton = button("Open on G2", #selector(toggleDisplay))
    private var pageActive = false {
        didSet {
            displayButton.setTitle(pageActive ? "Close on G2" : "Open on G2", for: .normal)
            displayButton.accessibilityHint = pageActive
                ? "Stops Homie G2 on the glasses and keeps Bluetooth connected."
                : "Shows Homie G2 on the glasses and enables ring controls."
            cancelPair()
            lockShown = " "
            clockTimer?.cancel()
            clockShown = " "
            batteryShown = " "
            endMicTask()
            micEpoch += 1
            mic = .idle
            holding = false
            reachedLimit = false
            request?.cancel()
            request = nil
            recording = RingRecording()
            submitOnStop = false
            if !quiet.active { resetReader() }
            pageGeneration += 1
            gestureCount = 0
            queuedText = nil
            sendingText = false
            layoutPending = false
        }
    }
    private var lines: [String] = []
    private let serialField = UITextField()
    private let scanDetails = UILabel()
    private let connectionDetails = UILabel()
    private let logs = UITextView()

    override func viewDidLoad() {
        super.viewDidLoad()
        batteries.log = { [weak self] in self?.append($0) }
        batteries.changed = { [weak self] in
            guard let self, self.quiet.active else { return }
            self.flushDisplay()
        }
        NotificationCenter.default.addObserver(self, selector: #selector(refreshClock),
            name: UIApplication.significantTimeChangeNotification, object: nil)
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "API key", style: .plain,
            target: self, action: #selector(editKey))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "Chats", style: .plain,
            target: self, action: #selector(chatMenu))
        do {
            let url = try Chats.file()
            chats = try Chats.load(from: url)
            chatFile = url
        } catch { append("Cannot open saved chats. Changes will be temporary.") }
        NotificationCenter.default.addObserver(self, selector: #selector(backgrounded),
            name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(resumed),
            name: UIApplication.didBecomeActiveNotification, object: nil)
        title = "Homie G2"
        view.backgroundColor = .systemBackground
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
        let model = UILabel()
        model.font = .preferredFont(forTextStyle: .headline)
        model.text = "GPT-6.3 Astra"
        let info = UIStackView(arrangedSubviews: [model, locationButton, sourcesButton])
        info.spacing = 8
        stack.addArrangedSubview(info)
        locationLookup.changed = { [weak self] in self?.refreshLocation() }
        refreshLocation()
        let selectors = UIStackView(arrangedSubviews: [effortButton, webButton])
        selectors.distribution = .fillEqually
        selectors.spacing = 8
        stack.addArrangedSubview(selectors)
        refreshInferenceControls()
        stack.addArrangedSubview(button("Import portal license JSON", #selector(importLicense)))
        stack.addArrangedSubview(button("Initialize SDK", #selector(initializeSDK)))
        stack.addArrangedSubview(button("Scan / refresh candidates", #selector(scan)))
        scanDetails.numberOfLines = 0
        scanDetails.text = "Scan: no observations"
        stack.addArrangedSubview(scanDetails)
        serialField.text = Bundle.main.object(forInfoDictionaryKey: "G2_SERIAL") as? String
        serialField.placeholder = "Set G2_SERIAL in Local.xcconfig"
        serialField.isEnabled = false
        serialField.borderStyle = .roundedRect
        serialField.autocorrectionType = .no
        serialField.autocapitalizationType = .none
        stack.addArrangedSubview(serialField)
        stack.addArrangedSubview(connectButton)
        connectionDetails.numberOfLines = 0
        connectionDetails.text = "Connection: not initialized"
        stack.addArrangedSubview(connectionDetails)
        let actions = UIStackView(arrangedSubviews: [
            displayButton, alignButton, gptButton
        ])
        actions.distribution = .fillEqually
        stack.addArrangedSubview(actions)
        let connectionActions = UIStackView(arrangedSubviews: [
            lockButton, button("Reconnect", #selector(reconnect)), button("Disconnect", #selector(disconnect))
        ])
        refreshLockButton()
        connectionActions.distribution = .fillEqually
        stack.addArrangedSubview(connectionActions)
        logs.isEditable = false
        logs.font = .monospacedSystemFont(ofSize: 11, weight: .regular)
        logs.accessibilityLabel = "Native SDK event log"
        stack.addArrangedSubview(logs)

        if !demo && !UserDefaults.standard.bool(forKey: localOnlyKey) && DeviceKey.read() != nil {
            enableGPTMode()
        }
        reconnectOnLaunch = gpt || displayTest
        if reconnectOnLaunch { recovery.open() }

        if let id = Bundle.main.bundleIdentifier,
           let url = Bundle.main.url(forResource: id + ".licenses", withExtension: "json", subdirectory: "Licenses") {
            loadLicense(from: url)
            if importedLicense != nil && CBManager.authorization == .allowedAlways {
                initializeSDK()
            }
        } else {
            append("No bundled license. Import the portal JSON to continue.")
        }
    }

    private func button(_ title: String, _ selector: Selector) -> UIButton {
        let button = UIButton(type: .system)
        button.setTitle(title, for: .normal)
        button.addTarget(self, action: selector, for: .touchUpInside)
        return button
    }

    @objc private func importLicense() {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
        picker.delegate = self
        present(picker, animated: true)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        guard let url = urls.first else { return }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        loadLicense(from: url)
    }

    private func loadLicense(from url: URL) {
        do {
            let data = try Data(contentsOf: url)
            // Validation belongs to the native model; do not transform or select entries here.
            let license = try EnterpriseLicenseBundle(jsonData: data)
            guard license.appID == Bundle.main.bundleIdentifier,
                  let serial = serialField.text, license.proof(for: serial) != nil else {
                append("License does not cover this app and glasses.")
                return
            }
            importedLicense = data
            append("License loaded. Tap Initialize SDK.")
        } catch {
            append("License rejected: \(type(of: error))")
        }
    }

    @objc private func initializeSDK() {
        guard let data = importedLicense else {
            append("Import the portal's license JSON first.")
            return
        }
        do {
            let bundle = try EnterpriseLicenseBundle(jsonData: data)
            ownerEpoch &+= 1
            let epoch = ownerEpoch
            sdk?.stopScan()
            sdk?.disconnect()
            opening = false
            pendingOpen?.cancel()
            readyOwner = nil
            batteries.stop()
            pageActive = false
            candidates.removeAll()
            sdk = EvenDevicesG2SDK(namespace: "homie-g2", licenseBundle: bundle,
                autoReconnect: true,
                onEvent: { [weak self] event in
                    guard let self, self.ownerEpoch == epoch else { return }
                    self.handle(event)
                },
                onEvenHubEvent: { [weak self] event in
                    guard let self, self.ownerEpoch == epoch else { return }
                    if event.phase == "active" {
                        self.opening = false
                        guard self.wantsPage else { self.closePage(); return }
                        guard !self.pageActive else { return }
                        self.pendingOpen?.cancel()
                        self.recovery.open()
                        self.lastHeartbeat = ProcessInfo.processInfo.systemUptime
                        self.pageActive = true
                        if self.adjusting { return }
                        if self.quiet.active {
                            self.showQuiet()
                        } else if self.demo {
                            self.demo = false
                            self.reader = ChatReader(turns: [Turn(question: "How do I scroll?", answer: "Slide down to read more and slide up to review older messages. Each swipe moves one page. At the beginning or end of the conversation the text stays still.")], bookmark: 0)
                            self.showAnswer()
                        } else {
                            self.renderScreen()
                        }
                    }
                    if event.phase == "input", let action = event.event {
                        if action == "audioEvent" {
                            if self.mic == .listening, self.holding,
                               let data = event.details["audioPcm"] as? Data {
                                self.pcmBytes += data.count
                                if self.recording.capture(data) { self.limitRecording() }
                            }
                            return
                        }
                        self.handleGesture(action, source: event.details["source"] as? String)
                    }
                    if event.phase == "heartbeat" {
                        self.lastHeartbeat = self.now
                        self.refreshQuietIfNeeded()
                    }
                    if ["closing", "closed", "failed"].contains(event.phase) {
                        self.opening = false
                        if self.pageActive { self.pageActive = false }
                        if event.phase != "closing" { self.retryOpening() }
                    }
                    self.append("EvenHub \(event.phase), heartbeat=\(event.heartbeatCount), event=\(event.event ?? "-"), failure=\(event.failure ?? "-")")
                })
            connectionDetails.text = "Connection: initialized; waiting for both legs"
            append("Initialized. Allow Bluetooth if prompted.")
            scan()
            if reconnectOnLaunch, let serial = serialField.text {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    guard let self, self.ownerEpoch == epoch, self.reconnectOnLaunch else { return }
                    for side in [G2Side.left, .right] {
                        if let value = UserDefaults.standard.string(forKey: self.endpointKey(serial, side)),
                           let id = UUID(uuidString: value), self.candidates[serial]?[side] == nil {
                            self.candidates[serial, default: [:]][side] = id
                        }
                    }
                    if self.candidates[serial]?.count == 2 { self.connectSelected() }
                }
            }
        } catch {
            append("Initialization rejected: \(type(of: error))")
        }
    }

    private func handle(_ event: G2Event) {
        if event.phase == .discovered, let side = event.side, let id = event.endpointID {
            guard event.serialNumber == serialField.text else {
                if !sawOtherPair { append("Detected a different G2 serial. Waiting for yours.") }
                sawOtherPair = true
                return
            }
            let changed = candidates[event.serialNumber]?[side] != id
            candidates[event.serialNumber, default: [:]][side] = id
            UserDefaults.standard.set(id.uuidString, forKey: endpointKey(event.serialNumber, side))
            let pair = candidates[event.serialNumber] ?? [:]
            let both = pair[.left] != nil && pair[.right] != nil
            let message = both ? "Both temples found. Tap Connect selected SN." :
                (side == .left ? "Left found. Waiting for right." : "Right found. Waiting for left.")
            scanDetails.text = message
            if changed { append(message) }
            if both && reconnectOnLaunch { connectSelected() }
            else if both { endScan() }
            else if let central = diagnosticCentral, central.state == .poweredOn {
                checkConnected(central)
            }
            return
        }
        if event.failure == .bluetoothUnavailable {
            scanDetails.text = "Check Bluetooth power and Homie G2 permission."
        }
        if event.phase == .ready && event.side == nil {
            if let pending = pendingRight, pending.serial == event.serialNumber {
                UserDefaults.standard.set(pending.id.uuidString, forKey: endpointKey(pending.serial, .right))
                candidates[pending.serial, default: [:]][.right] = pending.id
                append("Right temple saved after both sides authorized.")
            }
            pendingRight = nil
            readyOwner = (event.serialNumber, event.sessionGeneration)
            let pair = candidates[event.serialNumber]
            batteries.start(left: pair?[.left], right: pair?[.right])
            scanDetails.text = "Both temples authorized."
            if wantsPage && !pageActive && !opening {
                recovery.open()
                scheduleOpening(after: 3)
            }
        } else if event.phase == .connecting ||
                    (event.serialNumber == readyOwner?.sn && event.sessionGeneration == readyOwner?.session &&
                     event.phase != .ready && event.failure != .busy) {
            opening = false
            pendingOpen?.cancel()
            readyOwner = nil
            batteries.stop()
            pageActive = false
        }
        connectionDetails.text = "Connection: \(event.phase.rawValue)\nSN: \(event.serialNumber)\nBoth legs READY: \(readyOwner != nil)"
        append("G2 \(event.side?.rawValue ?? "pair") \(event.phase.rawValue), failure=\(event.failure?.rawValue ?? "-")")
    }

    private func retryOpening() {
        guard readyOwner != nil, !pageActive, !opening, wantsPage else { return }
        if let delay = recovery.retryDelay() {
            scheduleOpening(after: delay)
        } else {
            append("Could not reopen the display. Tap Reconnect.")
        }
    }

    private func scheduleOpening(after delay: TimeInterval) {
        pendingOpen?.cancel()
        let epoch = ownerEpoch
        let session = readyOwner?.session
        let generation = pageGeneration
        let work = DispatchWorkItem { [weak self] in
            guard let self, self.ownerEpoch == epoch, self.readyOwner?.session == session,
                  self.pageGeneration == generation, self.wantsPage, !self.pageActive else { return }
            self.showText()
        }
        pendingOpen = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    @objc private func scan() {
        guard let sdk else { append("Initialize first."); return }
        guard readyOwner == nil else { append("Already connected."); return }
        endScan()
        candidates.removeAll()
        sawOtherPair = false
        let epoch = scanEpoch
        scanDetails.text = "Looking for left and right temples…"
        append("Scanning for your G2…")
        sdk.scan()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            guard let self, self.scanEpoch == epoch else { return }
            if self.candidates.isEmpty {
                self.scanDetails.text = "No matching temples yet. Still scanning…"
            }
            self.append(self.scanDetails.text ?? "Still scanning…")
            self.diagnosticCentral = CBCentralManager(delegate: self, queue: .main,
                options: [CBCentralManagerOptionShowPowerAlertKey: false])
        }
    }

    private func endScan() {
        proposedRight = nil
        connectButton.setTitle("Connect selected SN", for: .normal)
        scanEpoch &+= 1
        sdk?.stopScan()
        diagnosticCentral = nil
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central === diagnosticCentral else { return }
        switch central.state {
        case .unauthorized: append("Allow Bluetooth for Homie G2 in Settings.")
        case .poweredOff: append("Turn on Bluetooth in Settings.")
        case .poweredOn:
            checkConnected(central)
        default: append("Bluetooth unavailable or starting.")
        }
    }

    private func endpointKey(_ serial: String, _ side: G2Side) -> String {
        "g2.\(serial).\(side.rawValue)"
    }

    private func checkConnected(_ central: CBCentralManager) {
        guard let serial = serialField.text else { return }
        let service = CBUUID(string: "00002760-08C2-11E1-9073-0E8AC72E8450")
        let devices = central.retrieveConnectedPeripherals(withServices: [service])
        append("iOS connected G2 endpoints: \(devices.count)")
        let matches = devices.filter { !pairedRightName.isEmpty && $0.name == pairedRightName }
        proposedRight = nil
        connectButton.setTitle("Connect selected SN", for: .normal)
        if matches.count == 1, let left = candidates[serial]?[.left],
           candidates[serial]?[.right] == nil, left != matches[0].identifier {
            proposedRight = matches[0].identifier
            scanDetails.text = "Left found. Confirm the right temple below."
            connectButton.setTitle("Connect with " + pairedRightName, for: .normal)
            append("Right matches Settings. Tap Connect to verify both temples.")
        }
        for device in devices {
            let name = device.name ?? ""
            let label = name.contains("_R_") ? "right" : name.contains("_L_") ? "left" : "unknown"
            // The name can explain a missing advertisement, but never binds a serial.
            let known = [G2Side.left, .right].first {
                UserDefaults.standard.string(forKey: endpointKey(serial, $0)) == device.identifier.uuidString
            }
            guard let side = known else {
                append("iOS holds an unverified endpoint (side: \(label)).")
                continue
            }
            if candidates[serial]?[side] == nil {
                candidates[serial, default: [:]][side] = device.identifier
                append("Recovered known \(side.rawValue) from iOS.")
            }
        }
        if let pair = candidates[serial], let left = pair[.left], let right = pair[.right], left != right {
            scanDetails.text = "Both temples found. Tap Connect selected SN."
            if reconnectOnLaunch { connectSelected() } else { endScan() }
        }
    }

    @objc private func connectSelected() {
        guard let sdk, let serial = serialField.text, let pair = candidates[serial],
              let left = pair[.left], let right = pair[.right] ?? proposedRight,
              let endpoints = G2EndpointPair(left: left, right: right) else {
            append("Scan both sides of the exact selected SN first.")
            return
        }
        guard readyOwner == nil else { append("Already connected."); return }
        reconnectOnLaunch = false
        pendingRight = pair[.right] == nil ? (serial, right) : nil
        endScan()
        scanDetails.text = "Verifying both temples…"
        // The native SDK does the exact SN license lookup before a new GATT attempt.
        sdk.connectG2(serialNumber: serial, endpointIDs: endpoints)
    }

    @objc private func backgrounded() {
        backgroundSince = ProcessInfo.processInfo.systemUptime
        append("Background entered, page active=\(pageActive)")
    }

    @objc private func resumed() {
        refreshLocation()
        guard let since = backgroundSince else { return }
        backgroundSince = nil
        refreshQuietIfNeeded()
        append("Resumed after \(Int(ProcessInfo.processInfo.systemUptime - since))s")
        guard wantsPage else { return }
        if readyOwner != nil && !pageActive && !opening {
            recovery.open()
            scheduleOpening(after: 1)
        }
        // Give native reconnection and heartbeat callbacks time to catch up after suspension.
        let epoch = ownerEpoch
        DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
            guard let self, self.ownerEpoch == epoch, self.backgroundSince == nil, self.wantsPage,
                  self.mic == .idle, self.request == nil else { return }
            if self.readyOwner == nil || (self.pageActive && self.now - (self.lastHeartbeat ?? 0) > 15) {
                self.reconnect()
            }
        }
    }

    @objc private func reconnect() {
        guard mic == .idle, request == nil else { append("Finish your question first."); return }
        recovery.open()
        reconnectOnLaunch = true
        append("Reconnecting to G2…")
        initializeSDK()
    }

    private func endMicTask() {
        if micTask != .invalid {
            UIApplication.shared.endBackgroundTask(micTask)
            micTask = .invalid
        }
    }

    @objc private func toggleGPT() {
        cancelPair()
        guard mic == .idle else { return }
        if gpt {
            clockTimer?.cancel()
            quiet = QuietScreen()
            UserDefaults.standard.set(true, forKey: localOnlyKey)
            gpt = false
            request?.cancel()
            request = nil
            micEpoch += 1
            endMicTask()
            resetReader()
            gptButton.setTitle("Enable GPT", for: .normal)
            if pageActive { display("Local only") }
            return
        }
        guard DeviceKey.read() != nil else { promptKey(enable: true); return }
        UserDefaults.standard.removeObject(forKey: localOnlyKey)
        enableGPTMode()
        if pageActive { renderScreen() }
        else if readyOwner != nil { showText() }
        else { reconnect() }
    }

    private func enableGPTMode() {
        resetReader()
        atHome = true
        clockTimer?.cancel()
        quiet = QuietScreen()
        gpt = true
        gptButton.setTitle("Disable GPT", for: .normal)
        append("GPT on. Ring release sends audio directly to OpenAI.")
    }

    private func refreshInferenceControls() {
        func configure(_ button: UIButton, label: String, value: String, actions: [UIAction]) {
            var config = UIButton.Configuration.tinted()
            config.title = value
            config.subtitle = label
            config.titleAlignment = .leading
            config.image = actions.isEmpty ? nil : UIImage(systemName: "chevron.down")
            config.imagePlacement = .trailing
            config.imagePadding = 6
            config.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 6, bottom: 8, trailing: 6)
            button.configuration = config
            button.accessibilityLabel = label
            button.accessibilityValue = value
            button.menu = actions.isEmpty ? nil : UIMenu(title: label, children: actions)
            button.showsMenuAsPrimaryAction = true
            button.isEnabled = !actions.isEmpty
        }
        configure(webButton, label: "Web access", value: inference.webMode.rawValue.capitalized,
                  actions: InferenceSettings.Web.allCases.map { mode in
            let action = UIAction(title: mode.rawValue.capitalized, state: inference.webMode == mode ? .on : .off) { [weak self] _ in
                self?.inference.web = mode
                self?.saveInference()
            }
            if #available(iOS 16.0, *) {
                switch mode {
                case .off: action.subtitle = "No web searches"
                case .auto: action.subtitle = "Search when needed · fees apply"
                case .always: action.subtitle = "Search every question · fees apply"
                }
            }
            return action
        })
        configure(effortButton, label: "Reasoning effort", value: inference.effort.title,
                  actions: InferenceSettings.Effort.allCases.map { effort in
            UIAction(title: effort.title, state: inference.effort == effort ? .on : .off) { [weak self] _ in
                self?.inference.effort = effort
                self?.saveInference()
            }
        })
    }

    private func saveInference() {
        inference.save()
        refreshInferenceControls()
        append("Settings saved for the next question.")
    }

    private func refreshLocation() {
        let value = locationLookup.allowed ? "On" : (locationLookup.enabled ? "Check" : "Off")
        locationButton.setTitle("Location: " + value, for: .normal)
    }

    @objc private func editLocation() {
        let alert = UIAlertController(title: "Location access",
            message: "For location questions, the model can request your precise latitude and longitude. Homie G2 sends them to OpenAI with your city and map matches. Apple receives location and place queries. No continuous tracking. An extra API call may apply. For locked use, choose Always in Settings.",
            preferredStyle: .alert)
        if locationLookup.enabled {
            alert.addAction(UIAlertAction(title: "Turn off", style: .default) { [weak self] _ in
                self?.locationLookup.enable(false)
            })
        }
        if !locationLookup.enabled || locationLookup.permission == .notDetermined {
            alert.addAction(UIAlertAction(title: "Enable", style: .default) { [weak self] _ in
                self?.locationLookup.enable(true)
            })
        }
        if locationLookup.allowed && locationLookup.permission == .authorizedWhenInUse {
            alert.addAction(UIAlertAction(title: "Request Always access", style: .default) { [weak self] _ in
                self?.locationLookup.requestBackground()
            })
        }
        alert.addAction(UIAlertAction(title: "iPhone Settings", style: .default) { _ in
            UIApplication.shared.open(URL(string: UIApplication.openSettingsURLString)!)
        })
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        present(alert, animated: true)
    }

    @objc private func editKey() { promptKey(enable: false) }

    private func promptKey(enable: Bool) {
        guard mic == .idle else { append("Finish recording first."); return }
        let saved = DeviceKey.read() != nil
        let alert = UIAlertController(title: saved ? "Replace OpenAI key" : "OpenAI API key",
            message: "Saved in Keychain on this iPhone only. With GPT enabled, releasing the ring sends audio and recent chat text to OpenAI. API charges may apply.",
            preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = "Paste secret key"
            field.isSecureTextEntry = true
            field.autocorrectionType = .no
            field.autocapitalizationType = .none
            field.smartDashesType = .no
            field.smartQuotesType = .no
        }
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        if saved {
            alert.addAction(UIAlertAction(title: "Remove from iPhone", style: .destructive) { [weak self] _ in
                guard let self, self.mic == .idle else { return }
                if self.gpt { self.toggleGPT() }
                self.append(DeviceKey.remove() ? "Key removed from iPhone." : "Keychain removal failed.")
            })
        }
        alert.addAction(UIAlertAction(title: enable ? "Save and enable" : "Save", style: .default) { [weak self, weak alert] _ in
            guard let self, let field = alert?.textFields?.first else { return }
            let key = (field.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            field.text = nil
            guard key.hasPrefix("sk-"), key.count > 12, key.utf8.allSatisfy({ (33...126).contains($0) }) else {
                self.append("Invalid key format. Tap API key to try again.")
                return
            }
            guard DeviceKey.save(key), DeviceKey.read() == key else {
                self.append("Keychain save failed. Tap API key to retry.")
                return
            }
            self.append("API key saved on this iPhone.")
            if enable && !self.gpt { self.toggleGPT() }
        })
        present(alert, animated: true)
    }

    private func submitQuestion() {
        let epoch = micEpoch
        display("Thinking")
        var lookup: OpenAIClient.Lookup?
        append(locationLookup.allowed ? "Location tools available" : "Location tools unavailable")
        if locationLookup.allowed {
            lookup = { [weak self] query in
                guard let self, self.micEpoch == epoch else { throw CancellationError() }
                switch query {
                case .location: self.append("Current location requested")
                case .landmark: self.append("Directional landmark requested")
                }
                self.display("Checking map")
                let matches = try await self.locationLookup.search(query)
                self.append("Location lookup completed")
                return matches
            }
        }
        request = OpenAIClient.shared.request(audio: recording.data, history: chats.current?.turns ?? [], settings: inference,
            lookup: lookup, searching: { [weak self] in
                guard let self, self.micEpoch == epoch else { return }
                self.append("Web search started")
                self.display("Searching")
            }) { [weak self] answer, error in
            guard let self, self.micEpoch == epoch else { return }
            self.request = nil
            self.endMicTask()
            guard let answer else {
                self.append(error ?? "No answer")
                self.display(error ?? "No answer")
                return
            }
            self.chats.record(answer.turn, title: answer.title)
            self.persistChats()
            self.reader = self.chats.current!.reader
            self.append("GPT answer received, sources: " + String(answer.turn.sources?.count ?? 0))
            self.showAnswer()
        }
        recording = RingRecording()
    }

    private func persistChats() {
        guard let chatFile else { return }
        do { try chats.save(to: chatFile) }
        catch { append("Could not save chats. Keep Homie G2 open.") }
    }

    private func renderScreen() {
        guard pageActive else { return }
        guard gpt else { display("Hold ring"); return }
        if atHome {
            chats.focusHome()
            displayRevision += 1
            append("Home")
            enqueueScreen(chats.home())
        } else {
            reader = chats.current?.reader ?? ChatReader()
            if reader.isEmpty { display("Hold to talk") } else { showAnswer() }
        }
    }

    private func goHome() {
        atHome = true
        resetReader()
        if mic != .idle {
            reachedLimit = false
            submitOnStop = false
            recording = RingRecording()
            stopMic()
        } else if request != nil {
            micEpoch += 1
            request?.cancel()
            request = nil
            endMicTask()
        }
        renderScreen()
    }

    @objc private func showSources() {
        let controller = UIViewController()
        controller.title = "Sources"
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.adjustsFontForContentSizeCategory = true
        view.textContainerInset = UIEdgeInsets(top: 20, left: 16, bottom: 40, right: 16)
        let content = NSMutableAttributedString()
        func add(_ text: String, _ style: UIFont.TextStyle, link: URL? = nil) {
            var attributes: [NSAttributedString.Key: Any] = [.font: UIFont.preferredFont(forTextStyle: style),
                                                               .foregroundColor: UIColor.label]
            if let link { attributes[.link] = link }
            content.append(NSAttributedString(string: text, attributes: attributes))
        }
        for turn in (chats.current?.turns ?? []).reversed() {
            guard let sources = turn.sources, !sources.isEmpty else { continue }
            add(turn.question + "\n\n", .headline)
            let answer = NSMutableAttributedString(string: turn.answer, attributes: [
                .font: UIFont.preferredFont(forTextStyle: .body), .foregroundColor: UIColor.label])
            for (index, source) in sources.enumerated() {
                let marker = "[\(index + 1)]"
                var range = NSRange(location: 0, length: answer.length)
                while range.length > 0 {
                    let match = (answer.string as NSString).range(of: marker, range: range)
                    if match.location == NSNotFound { break }
                    answer.addAttribute(.link, value: source.url, range: match)
                    range = NSRange(location: NSMaxRange(match), length: answer.length - NSMaxRange(match))
                }
            }
            content.append(answer)
            add("\n\n", .body)
            for (index, source) in sources.enumerated() {
                add("[\(index + 1)] \(source.title)\n", .headline, link: source.url)
                add((source.url.host ?? "") + "\n\n", .footnote)
            }
            add("\n", .body)
        }
        if content.length == 0 { add("No web citations in this chat yet.", .body) }
        view.attributedText = content
        view.linkTextAttributes = [.foregroundColor: UIColor.link, .underlineStyle: NSUnderlineStyle.single.rawValue]
        controller.view = view
        navigationController?.pushViewController(controller, animated: true)
    }

    @objc private func chatMenu() {
        cancelPair()
        guard !quiet.active else { append(inputLock.locked ? "Unlock inputs first." : "Tap the ring to wake the display first."); return }
        guard mic == .idle, request == nil else { append("Finish your question first."); return }
        let menu = UIAlertController(title: "Chats", message: gpt ? "Open on glasses" : "Enable GPT to open a chat.",
                                     preferredStyle: .actionSheet)
        func add(_ name: String, _ id: UUID?) {
            let action = UIAlertAction(title: name, style: .default) { [weak self] _ in
                guard let self, self.gpt, self.mic == .idle, self.request == nil else { return }
                self.chats.select(id)
                self.persistChats()
                self.atHome = false
                if self.pageActive { self.renderScreen() } else { self.showText() }
            }
            action.isEnabled = gpt
            menu.addAction(action)
        }
        for chat in chats.items { add(chat.title, chat.id) }
        if let chat = chats.current {
            menu.addAction(UIAlertAction(title: "Delete selected chat", style: .destructive) { [weak self] _ in
                self?.confirmDelete(chat)
            })
        }
        menu.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        menu.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        present(menu, animated: true)
    }

    private func confirmDelete(_ chat: Chat) {
        let alert = UIAlertController(title: "Delete this chat?", message: chat.title, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { [weak self] _ in
            guard let self, self.mic == .idle, self.request == nil else { return }
            let wasSelected = self.chats.selected == chat.id
            self.chats.delete(chat.id)
            self.persistChats()
            if wasSelected { self.goHome() } else if self.atHome { self.renderScreen() }
        })
        present(alert, animated: true)
    }

    private func resetReader() {
        displayRevision += 1
        queuedText = nil
        reader = ChatReader()
    }

    private func showAnswer() {
        guard !reader.isEmpty, pageActive else { return }
        displayRevision += 1
        enqueueScreen(reader.visible)
    }

    private func handleGesture(_ action: String, source: String?) {
        if action == "foregroundExit" { cancelPair(); stopMic(); return }
        guard !adjusting else { return }
        let labels = ["click": "Tap", "doubleClick": "Double tap",
                      "scrollUp": "Swipe up", "scrollDown": "Swipe down",
                      "longPress": "Hold", "longPressRelease": "Release"]
        guard pageActive, let label = labels[action] else { return }
        pendingPair?.cancel()
        pendingPair = nil
        switch inputLock.handle(action, source: source, at: now, idle: mic == .idle && request == nil) {
        case .ignore: return
        case .changed: inputLockChanged()
        case .forward: performGesture(action, source: source, label: label)
        case .wait:
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.inputLock.finishPair() else { return }
                self.pendingPair = nil
                self.performGesture(action, source: source, label: label)
            }
            pendingPair = work
            DispatchQueue.main.asyncAfter(deadline: .now() + InputLock.interval, execute: work)
        }
    }

    private func cancelPair() {
        pendingPair?.cancel()
        pendingPair = nil
        inputLock.cancelPending()
    }

    private func refreshLockButton() {
        lockButton.setTitle(inputLock.locked ? "Unlock inputs" : "Lock inputs", for: .normal)
        lockButton.accessibilityHint = "Double-tap the ring twice to lock or unlock."
    }

    @objc private func toggleInputLock() {
        guard mic == .idle, request == nil else { append("Finish your question first."); return }
        cancelPair()
        inputLock.toggle(at: now)
        inputLockChanged()
    }

    private func inputLockChanged() {
        UserDefaults.standard.set(inputLock.locked, forKey: "inputsLocked")
        refreshLockButton()
        append(inputLock.locked ? "Inputs locked" : "Inputs unlocked")
        flushDisplay()
    }

    private func performGesture(_ action: String, source: String?, label: String) {
        guard pageActive, !adjusting, !inputLock.locked else { return }
        if quiet.active {
            if quiet.wake(action) {
                clockTimer?.cancel()
                append("Quiet screen dismissed")
                displayRevision += 1
                enqueueScreen(lastScreen)
            }
            return
        }
        gestureCount += 1
        let title = "\(label)  \(gestureCount)"
        append("Gesture \(title) from \(source ?? "unknown")")
        if gpt && action == "doubleClick" {
            if !atHome { goHome() }
            else if mic == .idle && request == nil {
                quiet.enter()
                showQuiet()
            }
            return
        }
        guard request == nil else { return }
        if mic == .idle, ["scrollUp", "scrollDown", "click"].contains(action) {
            if gpt && atHome {
                if action == "click" {
                    guard chats.current != nil else { return }
                    atHome = false
                } else {
                    chats.step(action == "scrollUp" ? -1 : 1)
                    persistChats()
                }
                renderScreen()
                return
            }
            if !reader.isEmpty {
                guard reader.navigate(action) else { return }
                if gpt {
                    chats.bookmark(reader.top)
                    persistChats()
                }
                showAnswer()
                return
            }
            if gpt { renderScreen(); return }
        }
        if action == "longPressRelease" {
            guard source == "ring", holding || reachedLimit else { return }
            submitOnStop = gpt
            reachedLimit = false
            if mic == .awaitingRelease {
                mic = .idle
                finishRecording()
            } else { stopMic() }
            return
        }
        if action == "longPress", source == "ring", mic == .idle,
           wantsPage, let lastHeartbeat,
           ProcessInfo.processInfo.systemUptime - lastHeartbeat < 12 {
            if gpt && atHome {
                atHome = false
                chats.select(nil)
                resetReader()
            }
            micEpoch += 1
            let epoch = micEpoch
            micTask = UIApplication.shared.beginBackgroundTask(withName: "Finish ring question") { [weak self] in
                guard let self, self.micEpoch == epoch else { return }
                self.limitRecording()
                self.endMicTask()
            }
            recording = RingRecording()
            submitOnStop = false
            holding = true
            pcmBytes = 0
            reachedLimit = false
            displayRevision += 1
            mic = .starting
            queuedText = nil
            controlMic(true)
        } else if mic == .idle && !gpt {
            display(title)
        }
    }

    private func limitRecording() {
        guard mic == .listening, holding else { return }
        reachedLimit = gpt
        stopMic()
    }

    @objc private func stopMic() {
        if mic == .awaitingRelease {
            mic = .idle
            reachedLimit = false
            recording = RingRecording()
            endMicTask()
        }
        holding = false
        if mic == .listening {
            mic = .stopping
            controlMic(false)
        }
    }

    private func controlMic(_ enabled: Bool, retry: Int = 0) {
        guard pageActive, let sdk else { return }
        if enabled && !holding {
            mic = .idle
            endMicTask()
            if gpt && atHome { renderScreen() } else if reader.isEmpty { display("Hold longer") } else { showAnswer() }
            return
        }
        let epoch = micEpoch
        sdk.executeEvenHubCommand(commandName: "audioControl", parameters: ["enabled": enabled]) { [weak self] result in
            guard let self, self.micEpoch == epoch else { return }
            switch result {
            case .failure(.busy) where retry < 35:
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    guard self?.micEpoch == epoch else { return }
                    self?.controlMic(enabled, retry: retry + 1)
                }
            case .failure(let error):
                self.recording = RingRecording()
                self.append("Microphone command failed: \(error)")
                self.endMicTask()
                self.mic = .idle
                self.holding = false
                if enabled && self.gpt && self.atHome { self.renderScreen() } else if enabled { self.display("Mic unavailable") } else { self.closePage() }
            case .success where enabled:
                self.mic = .listening
                if self.holding {
                    self.append("G2 microphone enabled")
                    self.display("Listening")
                    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(RingRecording.seconds - 10)) { [weak self] in
                        guard let self, self.micEpoch == epoch, self.mic == .listening else { return }
                        self.display("10 seconds left")
                    }
                    DispatchQueue.main.asyncAfter(deadline: .now() + .seconds(RingRecording.seconds)) { [weak self] in
                        guard let self, self.micEpoch == epoch else { return }
                        self.limitRecording()
                    }
                } else { self.stopMic() }
            case .success:
                if self.reachedLimit {
                    self.mic = .awaitingRelease
                    self.display("Release to send")
                } else {
                    self.mic = .idle
                    self.finishRecording()
                }
            }
        }
    }

    private func finishRecording() {
        if gpt && submitOnStop && recording.usable {
            submitQuestion()
            return
        }
        defer { recording = RingRecording() }
        endMicTask()
        if !gpt {
            let seconds = Double(pcmBytes) / 32000
            let summary = String(format: "%.1fs %dKB", seconds, pcmBytes / 1000)
            append("Mic off. \(summary), \(pcmBytes) bytes, nonzero=\(recording.hasSignal)")
            display(pcmBytes == 0 ? "No audio" : summary)
        } else if atHome { renderScreen() }
        else if reader.isEmpty { display(submitOnStop ? "No audio" : "Cancelled") }
        else { showAnswer() }
    }

    private func display(_ title: String) {
        displayRevision += 1
        let pad = String(repeating: " ", count: max(0, (32 - title.count) / 2))
        enqueueScreen("\n\n" + pad + title)
    }

    private func refreshQuietIfNeeded() {
        if quiet.active, pageActive, QuietClock.text(at: Date()) != clockShown { refreshClock() }
    }

    private func showQuiet() {
        displayRevision += 1
        queuedText = " "
        append("Quiet screen")
        refreshClock()
    }

    @objc private func refreshClock() {
        guard !adjusting, quiet.active, pageActive else { return }
        clockTimer?.cancel()
        let timer = DispatchWorkItem { [weak self] in self?.refreshClock() }
        clockTimer = timer
        let delay = 60 - Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay + 0.05, execute: timer)
        batteries.refresh()
        flushDisplay()
    }

    private func enqueueScreen(_ text: String) {
        lastScreen = text
        guard !quiet.active else { return }
        queuedText = text
        flushDisplay()
    }

    @objc private func adjustPosition() {
        guard mic == .idle, request == nil else { append("Finish your question first."); return }
        guard pageActive else { append("Open on G2 before adjusting position."); return }
        let controller = PositionController()
        controller.position = position
        adjusting = true
        cancelPair()
        clockTimer?.cancel()
        controller.onMove = { [weak self] position in
            guard let self else { return }
            self.position = position
            position.save()
            self.layoutPending = true
            self.queuedText = nil
            self.flushDisplay()
        }
        controller.onFinish = { [weak self] in
            guard let self else { return }
            self.adjusting = false
            self.layoutPending = true
            if self.quiet.active { self.showQuiet() } else { self.renderScreen() }
        }
        navigationController?.pushViewController(controller, animated: true)
    }

    private func rebuildDisplay(_ sdk: EvenDevicesG2SDK, retry: Int) {
        let generation = pageGeneration
        let preview = adjusting
        let content = preview ? "\n\n          Position" : (quiet.active ? " " : lastScreen)
        layoutPending = false
        queuedText = nil
        sendingText = true
        sdk.executeEvenHubCommand(commandName: "rebuildPage", parameters: position.layout(content: content, preview: preview)) { [weak self] result in
            guard let self, self.pageGeneration == generation else { return }
            self.sendingText = false
            if case .failure(let error) = result {
                if retry < 6 {
                    self.layoutPending = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
                        guard self?.pageGeneration == generation else { return }
                        self?.flushDisplay(retry: retry + 1)
                    }
                } else {
                    self.append("Reopening to apply position: \(error)")
                    do { try sdk.closeEvenHub() } catch { self.reconnect() }
                }
                return
            }
            self.lockShown = " "
            self.clockShown = " "
            self.batteryShown = " "
            self.flushDisplay()
        }
    }

    private func flushDisplay(retry: Int = 0) {
        guard pageActive, !sendingText, let sdk else { return }
        if layoutPending { rebuildDisplay(sdk, retry: retry); return }
        guard !adjusting else { return }
        let indicator = queuedText == nil
        let clock = quiet.active ? QuietClock.text(at: Date()) : " "
        let levels = batteries.levels
        let battery = quiet.active ? QuietClock.battery(left: levels[.left], right: levels[.right], ring: levels[.ring]) : " "
        let lock = inputLock.locked ? "Locked" : " "
        let text: String
        let id: Int
        let name: String
        if let queuedText { (id, name, text) = (1, "gesture", queuedText) }
        else if lockShown != lock { (id, name, text) = (4, "lock", lock) }
        else if clockShown != clock { (id, name, text) = (2, "status", clock) }
        else if batteryShown != battery { (id, name, text) = (3, "charge", battery) }
        else { return }
        let generation = pageGeneration
        let revision = displayRevision
        queuedText = nil
        sendingText = true
        sdk.executeEvenHubCommand(commandName: "updateText", parameters: [
            "containerId": id, "containerName": name, "content": text
        ]) { [weak self] result in
            guard let self, self.pageGeneration == generation else { return }
            self.sendingText = false
            if case .failure(let error) = result, retry < 8, error == .busy || (retry < 2 && (indicator || self.quiet.active)) {
                if !indicator && self.queuedText == nil && revision == self.displayRevision {
                    self.queuedText = text
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    guard let self, self.pageGeneration == generation else { return }
                    self.flushDisplay(retry: retry + 1)
                }
                return
            }
            switch result {
            case .failure(let error):
                self.append("Display update failed: \(error)")
                if indicator && self.queuedText == nil { return }
            case .success:
                if indicator {
                    if id == 4 { self.lockShown = text }
                    else if id == 2 {
                        self.clockShown = text
                        self.append(text == " " ? "Quiet clock off" : "Quiet clock " + text)
                    } else { self.batteryShown = text }
                } else if revision == self.displayRevision && !self.reader.isEmpty && text == self.reader.visible { self.append("Chat line \(self.reader.top + 1)") }
                else { self.append("Display updated") }
            }
            self.flushDisplay()
        }
    }

    @objc private func toggleDisplay() {
        if pageActive {
            closePage()
        } else {
            quiet = QuietScreen()
            recovery.open()
            if readyOwner == nil { reconnect() } else { showText() }
        }
    }

    private func showText() {
        guard let sdk, let session = readyOwner?.session else { append("Connect both temples first."); return }
        guard mic == .idle, request == nil else { return }
        guard !pageActive else { if !quiet.active { renderScreen() }; return }
        guard !opening else { return }
        if !wantsPage { recovery.open() }
        opening = true
        let layout = position.layout(content: adjusting ? "\n\n          Position" : " ", preview: adjusting)
        let epoch = ownerEpoch
        sdk.executeEvenHubCommand(commandName: "createPage", parameters: layout) { [weak self] result in
            guard let self, self.ownerEpoch == epoch, self.readyOwner?.session == session else { return }
            if case .failure(let error) = result, self.opening {
                self.opening = false
                self.append("Display failed: \(error)")
                self.retryOpening()
            }
        }
    }

    @objc private func closePage() {
        cancelPair()
        recovery.close()
        pendingOpen?.cancel()
        opening = false
        guard let sdk else { return }
        do { try sdk.closeEvenHub() }
        catch { append("Page shutdown rejected: \(error)") }
    }

    @objc private func syncTime() {
        guard let sdk, readyOwner != nil, !pageActive else {
            append("Time sync requires READY and a closed EvenHub page.")
            return
        }
        let epoch = ownerEpoch
        let session = readyOwner?.session
        sdk.syncTime { [weak self] result in
            guard let self, self.ownerEpoch == epoch, self.readyOwner?.session == session else { return }
            self.append("Time sync result: \(result)")
        }
    }


    @objc private func disconnect() {
        cancelPair()
        reconnectOnLaunch = false
        recovery.close()
        pendingOpen?.cancel()
        opening = false
        // Clear host state before callbacks from native cancellation can arrive.
        readyOwner = nil
        batteries.stop()
        pageActive = false
        endScan()
        sdk?.disconnect()
        connectionDetails.text = "Connection: disconnected"
    }

    private func append(_ line: String) {
        // Bound the visible log; never dump license JSON, signature or PCM bytes.
        lines.append(line)
        if lines.count > 40 { lines.removeFirst(lines.count - 40) }
        #if DEBUG
        print("[\(Int(ProcessInfo.processInfo.systemUptime)) \(UIApplication.shared.applicationState == .background ? "BG" : "FG")] \(line)")
        #endif
        logs.text = lines.joined(separator: "\n")
        logs.scrollRangeToVisible(NSRange(location: logs.text.utf16.count, length: 0))
    }
}

// Separate CoreBluetooth client so battery reads never replace the SDK's delegate.
private final class BatteryReader: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate {
    enum Part: String { case left, right, ring }
    private let service = CBUUID(string: "180F")
    private let level = CBUUID(string: "2A19")
    private var central: CBCentralManager!
    private var temples: [UUID: Part] = [:]
    private var pending: [UUID: CBPeripheral] = [:]
    private var nextCheck: TimeInterval = 0
    private(set) var levels: [Part: Int] = [:]
    var changed: (() -> Void)?
    var log: ((String) -> Void)?

    func start(left: UUID?, right: UUID?) {
        stop()
        if let left { temples[left] = .left }
        if let right { temples[right] = .right }
        central = CBCentralManager(delegate: self, queue: .main)
    }

    func stop() {
        for device in pending.values { central.cancelPeripheralConnection(device) }
        central?.delegate = nil
        central = nil
        pending.removeAll()
        levels.removeAll()
        temples.removeAll()
        nextCheck = 0
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        if central.state == .poweredOn { refresh() }
        else {
            pending.removeAll()
            levels.removeAll()
            nextCheck = 0
            changed?()
        }
    }

    private func part(_ device: CBPeripheral) -> Part? {
        if let side = temples[device.identifier] { return side }
        guard let name = Bundle.main.object(forInfoDictionaryKey: "R1_NAME") as? String, !name.isEmpty else { return nil }
        return device.name?.uppercased() == name.uppercased() ? .ring : nil
    }

    func refresh() {
        let now = ProcessInfo.processInfo.systemUptime
        guard let central, central.state == .poweredOn, now >= nextCheck else { return }
        nextCheck = now + 300
        let devices = central.retrieveConnectedPeripherals(withServices: [
            service, CBUUID(string: "180A"), CBUUID(string: "1800"),
            CBUUID(string: "00002760-08C2-11E1-9073-0E8AC72E8450")])
        var found = Set<Part>()
        for device in devices {
            guard let part = part(device), found.insert(part).inserted else { continue }
            pending[device.identifier] = device
            device.delegate = self
            central.connect(device)
            DispatchQueue.main.asyncAfter(deadline: .now() + 10) { [weak self] in
                self?.finish(device, value: nil)
            }
        }
        levels = levels.filter { found.contains($0.key) }
        log?("Battery check: " + found.map { $0.rawValue }.sorted().joined(separator: ", "))
        changed?()
    }

    private func finish(_ device: CBPeripheral, value: Int?) {
        guard pending[device.identifier] === device, let part = part(device) else { return }
        pending[device.identifier] = nil
        levels[part] = value
        log?("Battery \(part.rawValue): " + (value.map { "\($0)%" } ?? "unavailable"))
        central.cancelPeripheralConnection(device)
        changed?()
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        guard pending[peripheral.identifier] === peripheral else { return }
        peripheral.discoverServices([service])
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let battery = peripheral.services?.first(where: { $0.uuid == service })
        else { finish(peripheral, value: nil); return }
        peripheral.discoverCharacteristics([level], for: battery)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let item = service.characteristics?.first(where: {
            $0.uuid == level && $0.properties.contains(.read)
        }) else { finish(peripheral, value: nil); return }
        peripheral.readValue(for: item)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil, characteristic.uuid == level, characteristic.value?.count == 1,
              let byte = characteristic.value?.first, byte <= 100 else { finish(peripheral, value: nil); return }
        finish(peripheral, value: Int(byte))
    }
}
