import AppKit
import Foundation
import Darwin

final class AppModel: ObservableObject {
    static let shared = AppModel()

    @Published var system = SystemSnapshot()
    @Published var smc = SMCSnapshot.unavailable
    @Published var processes: [WireProcess] = []
    @Published var findings: [Finding] = []
    @Published var history: [HistoryPoint] = []
    @Published var helper: HelperStatus = .inactive
    @Published var spotlightPausedUntil: Date?
    @Published var status: StatusMessage?
    @Published var selectedFindingID: String?
    @Published var pendingKill: Finding?
    @Published var isDemo = false
    @Published var isShowingAllProcesses = false
    @Published var localBusyKeys: Set<String> = []

    @Published private var inFlightIDs: [Int: String] = [:]

    private let monitor = SystemMonitor()
    private let localSampler = ProcessSampler()
    private let samplerQueue = DispatchQueue(label: "com.mactune.sampler", qos: .utility)

    private var timer: DispatchSourceTimer?
    private var started = false
    private let samplingLock = NSLock()
    private var helperReadyForSampling = false
    private var lastHistoryAt = Date.distantPast

    private var demo = DemoSource()
    private var demoRefreshCount = 0

    private var helperClient: HelperClient?
    private var helperSocketPath: String?
    private var helloWorkItem: DispatchWorkItem?
    private var nextCommandID = 1
    private var pendingCompletions: [Int: (HelperResult) -> Void] = [:]
    private var silentCommandIDs = Set<Int>()
    private var smoothedCPUValue = 0.0

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        let environment = ProcessInfo.processInfo.environment
        let wantsDemo = environment["MACTUNE_DEMO"] == "1" || CommandLine.arguments.contains("--demo")

        if environment["MACTUNE_IDLE"] == "1" {
            return
        }

        if wantsDemo {
            demo = DemoSource(calm: environment["MACTUNE_DEMO_CALM"] == "1")
            startDemo()
        } else {
            startTimers()
            connectPrivileged()

            if let action = environment["MACTUNE_DEV_ACTION"] {
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.8) { [weak self] in
                    guard let self else { return }
                    switch action {
                    case "purge": self.purgeMemory()
                    case "spotlight": self.toggleSpotlight()
                    case "dns": self.flushDNS()
                    case "kill":
                        let name = environment["MACTUNE_DEV_KILL"] ?? ""
                        if let process = self.processes.first(where: {
                            $0.name.lowercased() == name.lowercased()
                        }) {
                            self.requestTerminate(process: process)
                            self.confirmKill()
                        }
                    default: break
                    }
                }
            }
        }
    }

    func shutdown() {
        timer?.cancel()
        timer = nil
        helloWorkItem?.cancel()
        helloWorkItem = nil

        if let client = helperClient {
            if helper.isReady {
                var command = HelperCommand(action: "shutdown")
                command.id = nextCommandID
                nextCommandID += 1
                _ = client.send(command)
            }
            client.close()
        }
        helperClient = nil
    }

    private func startTimers() {
        let timer = DispatchSource.makeTimerSource(queue: samplerQueue)
        timer.schedule(deadline: .now(), repeating: 2.0, leeway: .milliseconds(120))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let snapshot = self.monitor.sample()

            // Once the helper is streaming, its root sampler is authoritative.
            let useLocalSampler = !self.isSamplingHelperReady
            let localProcesses = useLocalSampler ? self.localSampler.sample() : []

            DispatchQueue.main.async {
                self.apply(system: snapshot)
                guard useLocalSampler, !localProcesses.isEmpty else { return }
                let visible = localProcesses.filter { !ProcessDisplay.isOwnUtility($0) }
                self.processes = visible
                self.recomputeFindings()
            }
        }
        timer.resume()
        self.timer = timer
    }

    private func startDemo() {
        isDemo = true
        helper = .inactive
        system = demo.system()
        smc = demo.smc()
        processes = demo.processes()
        history = demo.history()
        recomputeFindings()
        status = nil

        let timer = DispatchSource.makeTimerSource(queue: samplerQueue)
        timer.schedule(deadline: .now() + 0.6, repeating: 1.0, leeway: .milliseconds(120))
        timer.setEventHandler { [weak self] in
            DispatchQueue.main.async {
                self?.demoTick()
            }
        }
        timer.resume()
        self.timer = timer

        let environment = ProcessInfo.processInfo.environment
        if environment["MACTUNE_SHOW_PROCESSES"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.isShowingAllProcesses = true
            }
        }
        if environment["MACTUNE_SHOW_ALERT"] == "1" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self else { return }
                if let finding = self.findings.first(where: { $0.action == .terminate }) {
                    self.pendingKill = finding
                }
            }
        }
        switch environment["MACTUNE_DEMO_ACTION"] {
        case "cool":
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                self?.coolDown()
            }
        case "kill":
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self else { return }
                if let finding = self.findings.first(where: { $0.action == .terminate }) {
                    self.requestTerminate(finding)
                    self.confirmKill()
                }
            }
        default:
            break
        }
    }

    private func demoTick() {
        system = demo.system()
        updateSmoothedCPU(system.cpu.total)
        smc = demo.smc()
        demoRefreshCount += 1

        if demoRefreshCount % 2 == 0 {
            processes = demo.processes()
            recomputeFindings()
        }
        recordHistoryIfNeeded()
    }

    // MARK: - Sampling

    private func apply(system snapshot: SystemSnapshot) {
        updateSmoothedCPU(snapshot.cpu.total)
        system = snapshot
        recordHistoryIfNeeded()
    }

    private func updateSmoothedCPU(_ value: Double) {
        if smoothedCPUValue == 0 {
            smoothedCPUValue = value
        } else {
            smoothedCPUValue = smoothedCPUValue * 0.65 + value * 0.35
        }
    }

    private var isSamplingHelperReady: Bool {
        samplingLock.lock()
        defer { samplingLock.unlock() }
        return helperReadyForSampling
    }

    private func setSamplingHelperReady(_ ready: Bool) {
        samplingLock.lock()
        helperReadyForSampling = ready
        samplingLock.unlock()
    }

    private func recordHistoryIfNeeded() {
        guard smc.ok, let temp = smc.tempC else { return }
        let now = Date()
        guard now.timeIntervalSince(lastHistoryAt) >= 1.9 else { return }
        lastHistoryAt = now

        history.append(HistoryPoint(
            time: now,
            tempC: temp,
            fanRpm: smc.fanRpm,
            load: system.cpu.total
        ))
        if history.count > 120 {
            history.removeFirst(history.count - 120)
        }
    }

    func recomputeFindings() {
        let context = FindingEngine.Context(
            tempC: smc.tempC,
            thermal: system.thermal,
            spotlightPaused: spotlightPausedUntil != nil,
            memoryPressure: system.memory.pressure
        )
        let next = FindingEngine.make(processes: processes, context: context)
        if next != findings {
            findings = next
        }
        if let selected = selectedFindingID, !next.contains(where: { $0.id == selected }) {
            selectedFindingID = nil
        }
    }

    private func sampleSystemNow() {
        samplerQueue.async { [weak self] in
            guard let self else { return }
            let snapshot = self.monitor.sample()
            DispatchQueue.main.async {
                self.apply(system: snapshot)
            }
        }
    }

    private func refreshProcessesSoon() {
        samplerQueue.async { [weak self] in
            guard let self else { return }
            let list = self.localSampler.sample()
            DispatchQueue.main.async {
                guard !self.helper.isReady else { return }
                let visible = list.filter { !ProcessDisplay.isOwnUtility($0) }
                if !visible.isEmpty {
                    self.processes = visible
                    self.recomputeFindings()
                }
            }
        }
    }

    // MARK: - Derived

    var smoothedCPU: Double { smoothedCPUValue }

    var healthState: HealthState {
        if !isDemo && !helper.isReady { return .caution }
        if !isDemo && !smc.ok { return .caution }
        if system.memory.pressure == .critical { return .critical }
        if let temp = smc.tempC, temp >= 88 { return .critical }
        if system.thermal == .critical { return .critical }
        if smoothedCPUValue >= 85 { return .critical }
        if findings.contains(where: { $0.severity == .critical }) { return .critical }
        if let temp = smc.tempC, temp >= 76 { return .caution }
        if system.thermal == .serious { return .caution }
        if system.memory.pressure == .warning { return .caution }
        if smoothedCPUValue >= 60 { return .caution }
        if let fan = smc.fanRpm, fan >= 4000 { return .caution }
        if findings.contains(where: { $0.severity >= .high }) { return .caution }
        return .good
    }

    var healthSummary: String {
        if !isDemo && !helper.isReady {
            return "Grant access to read fan speed and temperature, and to apply fixes."
        }
        if !isDemo && !smc.ok {
            return "Fan and temperature are offline. CPU and memory are still being checked."
        }

        switch healthState {
        case .good:
            return "Cool, quiet and within range. Nothing needs your attention."
        case .caution:
            if system.memory.pressure != .normal {
                return "Memory is tight. Freeing it up gives macOS room to breathe."
            }
            if let temp = smc.tempC, temp >= 76 {
                return "Running warmer than usual. A quick cool-down will bring the fan down."
            }
            if let finding = topActionableFinding, finding.safety == .safe {
                return "One task is working harder than it needs to. The suggested fix takes a few seconds."
            }
            return "Your Mac is working harder than usual, but nothing is urgent."
        case .critical:
            if findings.contains(where: { $0.id == "kernel-task" }) {
                return "macOS is slowing the CPU to cool it down. Do the suggested fix and give it a minute."
            }
            return "Your Mac is under heavy strain. The suggested fix will bring it back down."
        }
    }

    private var topActionableFinding: Finding? {
        findings.first { $0.canPerformAction && $0.action != .openDisplays }
    }

    enum RecommendedFix {
        case coolDown
        case freeMemory
        case finding(Finding)
        case grantAccess
    }

    var recommendedFix: RecommendedFix? {
        if !isDemo && !helper.isReady {
            switch helper {
            case .unavailable, .inactive: return .grantAccess
            case .requesting, .connecting: return nil
            case .ready: break
            }
        }
        if !isDemo && !smc.ok { return nil }
        guard healthState != .good else { return nil }
        if isThermallyStrained { return .coolDown }
        if system.memory.pressure != .normal || system.memory.swapUsed > 1_500_000_000 {
            return .freeMemory
        }
        guard let finding = topActionableFinding else { return nil }
        guard finding.action != .openDisplays else { return nil }
        guard finding.safety == .safe else { return nil }
        return .finding(finding)
    }

    var recommendedTitle: String? {
        guard let fix = recommendedFix else { return nil }
        switch fix {
        case .coolDown: return "Cool down"
        case .freeMemory: return "Free up memory"
        case .finding(let finding): return finding.heroTitle.isEmpty ? finding.actionTitle : finding.heroTitle
        case .grantAccess: return "Grant access"
        }
    }

    var recommendedIcon: String {
        guard let fix = recommendedFix else { return "arrow.right" }
        switch fix {
        case .coolDown: return "snowflake"
        case .freeMemory: return "wind"
        case .grantAccess: return "lock.open"
        case .finding(let finding):
            switch finding.action {
            case .terminate: return "xmark"
            case .pauseSpotlight: return "pause"
            case .resumeSpotlight: return "play"
            case .coolDown: return "snowflake"
            case .openDisplays: return "display"
            case .none: return "arrow.right"
            }
        }
    }

    func performRecommended() {
        guard let fix = recommendedFix else { return }
        switch fix {
        case .coolDown:
            coolDown()
        case .freeMemory:
            purgeMemory()
        case .finding(let finding):
            if finding.action == .terminate {
                requestTerminate(finding)
            } else {
                perform(finding.action)
            }
        case .grantAccess:
            connectPrivileged()
        }
    }

    var isThermallyStrained: Bool {
        if let temp = smc.tempC, temp >= 76 { return true }
        if system.thermal.isStrained { return true }
        return findings.contains { $0.action == .coolDown }
    }

    var thermalHeadline: String {
        if isDemo { return system.thermal.label }
        if !smc.ok { return system.thermal.label }
        if let temp = smc.tempC, temp >= 76 { return "Hot" }
        return system.thermal.label
    }

    func isBusy(_ key: String) -> Bool {
        localBusyKeys.contains(key) || inFlightIDs.values.contains(key)
    }

    var smcStatusText: String {
        if smc.ok { return "Live" }
        if let error = smc.error, !error.isEmpty { return "Sensors unavailable" }
        if helper.isReady { return "Waiting for sensors" }
        return "Sensors offline"
    }

    // MARK: - Privileged helper

    func connectPrivileged() {
        guard !isDemo else { return }
        if case .requesting = helper { return }
        if case .connecting = helper { return }
        if helper.isReady { return }

        let environment = ProcessInfo.processInfo.environment
        if let socket = environment["MACTUNE_HELPER_SOCKET"],
           let token = environment["MACTUNE_HELPER_TOKEN"],
           !socket.isEmpty, !token.isEmpty {
            helper = .connecting
            helperSocketPath = socket
            attemptHelperConnection(token: token, socket: socket, attempt: 0)
            return
        }

        guard let helperPath = Elevation.helperBinaryPath() else {
            helper = .unavailable("The admin helper is missing from the app bundle")
            setSamplingHelperReady(false)
            return
        }

        helper = .requesting
        status = nil
        let token = Elevation.randomToken()
        let socket = "/tmp/mactune-\(getuid())-\(String(token.prefix(8))).sock"
        helperSocketPath = socket

        // Give the first frame time to paint behind the system dialog.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else { return }
            let result = Elevation.launch(
                helperPath: helperPath,
                socketPath: socket,
                token: token,
                uid: getuid()
            )

            switch result {
            case .success:
                self.helper = .connecting
                self.attemptHelperConnection(token: token, socket: socket, attempt: 0)
            case .failure(let failure):
                self.helper = .unavailable(failure.message)
            }
        }
    }

    private func attemptHelperConnection(token: String, socket: String, attempt: Int) {
        guard !isDemo else { return }
        guard helperSocketPath == socket else { return }
        if case .ready = helper { return }

        if let client = HelperClient.open(path: socket, token: token) {
            installHelper(client)
            return
        }

        if attempt >= 40 {
            helper = .unavailable("The admin helper did not start")
            return
        }

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) { [weak self] in
            DispatchQueue.main.async {
                self?.attemptHelperConnection(token: token, socket: socket, attempt: attempt + 1)
            }
        }
    }

    private func installHelper(_ client: HelperClient) {
        helperClient?.close()
        helperClient = client

        client.onLine = { [weak self] data in
            DispatchQueue.main.async {
                self?.handleHelperLine(data)
            }
        }
        client.onClose = { [weak self] reason in
            DispatchQueue.main.async {
                self?.handleHelperClose(reason)
            }
        }

        let work = DispatchWorkItem { [weak self, weak client] in
            guard let self else { return }
            if case .connecting = self.helper {
                self.helper = .unavailable("The admin helper did not answer")
                client?.close()
            }
        }
        helloWorkItem?.cancel()
        helloWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 4, execute: work)
    }

    private func handleHelperLine(_ data: Data) {
        guard let type = HelperJSON.type(of: data) else { return }

        switch type {
        case "hello":
            guard let hello = HelperJSON.decode(HelperHello.self, from: data) else { return }
            helloWorkItem?.cancel()
            helloWorkItem = nil
            helper = .ready(pid: hello.helperPid, isRoot: hello.isRoot)
            setSamplingHelperReady(true)
            status = nil

        case "sample":
            guard let sample = HelperJSON.decode(HelperSample.self, from: data) else { return }
            handleSample(sample)

        case "result":
            guard let result = HelperJSON.decode(HelperResult.self, from: data) else { return }
            handleResult(result)

        default:
            break
        }
    }

    private func handleSample(_ sample: HelperSample) {
        let smcDate = sample.smcTs.map { Date(timeIntervalSince1970: Double($0) / 1000) }
            ?? Date(timeIntervalSince1970: Double(sample.ts) / 1000)

        smc = SMCSnapshot(
            tempC: sample.tempC,
            fanRpm: sample.fanRpm,
            ok: sample.smcOk,
            updatedAt: smcDate,
            error: sample.smcError
        )

        if !sample.procs.isEmpty {
            processes = sample.procs.filter { !ProcessDisplay.isOwnUtility($0) }
            recomputeFindings()
        }
        recordHistoryIfNeeded()
    }

    private func handleResult(_ result: HelperResult) {
        if let paused = result.spotlightPausedUntil {
            if paused == 0 {
                spotlightPausedUntil = nil
            } else {
                spotlightPausedUntil = Date(timeIntervalSince1970: Double(paused) / 1000)
            }
        }

        let completion: ((HelperResult) -> Void)?
        let silent: Bool

        if let id = result.id {
            inFlightIDs.removeValue(forKey: id)
            completion = pendingCompletions.removeValue(forKey: id)
            silent = silentCommandIDs.remove(id) != nil
        } else {
            completion = nil
            silent = false
        }

        if !silent {
            status = StatusMessage(
                text: result.message,
                kind: result.ok ? .success : .error
            )
        }

        completion?(result)

        if result.message.localizedCaseInsensitiveContains("purged") || result.reclaimedBytes != nil {
            sampleSystemNow()
        }
        refreshProcessesSoon()
    }

    private func handleHelperClose(_ reason: String) {
        guard !isDemo else { return }
        helperClient = nil
        helper = .unavailable(reason)
        setSamplingHelperReady(false)
        smc.ok = false
        inFlightIDs.removeAll()
        pendingCompletions.removeAll()
        silentCommandIDs.removeAll()
        localBusyKeys.removeAll()
        status = StatusMessage(text: reason, kind: .error)
    }

    @discardableResult
    private func send(
        _ command: HelperCommand,
        key: String,
        announce: Bool = true,
        completion: ((HelperResult) -> Void)? = nil
    ) -> Bool {
        guard let client = helperClient, helper.isReady else {
            status = StatusMessage(text: "Admin access is required for this repair", kind: .error)
            return false
        }

        let id = nextCommandID
        nextCommandID += 1

        var payload = command
        payload.id = id

        guard client.send(payload) else {
            status = StatusMessage(text: "The admin helper is not connected", kind: .error)
            return false
        }

        inFlightIDs[id] = key
        if !announce {
            silentCommandIDs.insert(id)
        }
        if let completion {
            pendingCompletions[id] = completion
        }
        return true
    }

    private func requireAdmin() {
        if case .requesting = helper {
            status = StatusMessage(text: "Still waiting for administrator approval", kind: .info)
        } else if case .connecting = helper {
            status = StatusMessage(text: "The admin helper is still starting", kind: .info)
        } else {
            status = StatusMessage(text: "Admin access is required for this repair", kind: .error)
        }
    }

    // MARK: - Finding actions

    func select(_ finding: Finding) {
        selectedFindingID = finding.id
    }

    func requestTerminateSelected() {
        guard
            let id = selectedFindingID,
            let finding = findings.first(where: { $0.id == id })
        else {
            status = StatusMessage(text: "Select an item first", kind: .info)
            return
        }
        guard finding.isSafeToClose else {
            status = StatusMessage(
                text: finding.safety == .locked
                    ? "Leave this one running. Use the suggested fix instead."
                    : "There is no safe close action for this item.",
                kind: .info
            )
            return
        }
        requestTerminate(finding)
    }

    func requestTerminate(_ finding: Finding) {
        guard finding.isSafeToClose else {
            status = StatusMessage(
                text: "This item is managed by macOS. Use the suggested fix instead.",
                kind: .info
            )
            return
        }
        pendingKill = finding
    }

    func requestTerminate(process: WireProcess) {
        let safety = ProcessDisplay.safety(for: process)
        guard safety.isSafe else {
            status = StatusMessage(text: "Leave this process running. macOS needs it.", kind: .info)
            return
        }

        let name = ProcessDisplay.friendlyName(process)
        let finding = Finding(
            id: "process-\(process.pid)",
            title: name,
            detail: process.runsAsRoot
                ? "This process runs as root. Restarting it is safe; macOS starts it again on its own."
                : "The app closes this process immediately. Unsaved work may be lost.",
            cpu: process.cpu,
            targets: [KillTarget(pid: process.pid, expectedName: process.name)],
            root: process.runsAsRoot,
            severity: .medium,
            action: .terminate,
            icon: ProcessDisplay.icon(for: process),
            safety: .safe,
            safetyLabel: safety.label,
            actionTitle: safety == .safeRestart ? "Restart" : "Close",
            confirmTitle: safety == .safeRestart ? "Restart \(name)?" : "Close \(name)?",
            heroTitle: safety == .safeRestart ? "Restart \(name)" : "Close \(name)"
        )
        pendingKill = finding
    }

    func confirmKill() {
        guard let finding = pendingKill else { return }
        pendingKill = nil

        guard finding.action == .terminate else { return }

        if isDemo {
            demoKill(finding)
            return
        }

        let rootTarget = finding.targets.contains { target in
            processes.first(where: { $0.pid == target.pid })?.runsAsRoot ?? finding.root
        }

        if helper.isReady {
            let command = HelperCommand(
                action: "kill",
                targets: finding.targets,
                confirmRoot: true
            )
            _ = send(command, key: "kill") { [weak self] result in
                guard let self, result.ok else { return }
                let removed = Set(finding.targets.map(\.pid))
                self.processes.removeAll { removed.contains($0.pid) }
                if self.selectedFindingID == finding.id {
                    self.selectedFindingID = nil
                }
                self.recomputeFindings()
            }
            return
        }

        if rootTarget {
            status = StatusMessage(text: "Admin access is required to stop a root process", kind: .error)
            return
        }

        localBusyKeys.insert("kill")
        LocalActions.terminate(targets: finding.targets) { [weak self] outcome in
            guard let self else { return }
            self.localBusyKeys.remove("kill")
            self.status = StatusMessage(text: outcome.message, kind: outcome.ok ? .success : .error)
            if outcome.ok {
                let removed = Set(finding.targets.map(\.pid))
                self.processes.removeAll { removed.contains($0.pid) }
                if self.selectedFindingID == finding.id {
                    self.selectedFindingID = nil
                }
                self.recomputeFindings()
            }
            self.refreshProcessesSoon()
        }
    }

    func perform(_ action: FindingAction) {
        switch action {
        case .terminate:
            requestTerminateSelected()
        case .pauseSpotlight:
            toggleSpotlight()
        case .resumeSpotlight:
            toggleSpotlight()
        case .coolDown:
            coolDown()
        case .openDisplays:
            openDisplaySettings()
        case .none:
            break
        }
    }

    func openDisplaySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.displays") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Repairs

    func purgeMemory() {
        if isDemo {
            demoPurge()
            return
        }
        guard helper.isReady else {
            requireAdmin()
            return
        }
        guard !isBusy("purge") else { return }
        _ = send(HelperCommand(action: "purge"), key: "purge") { [weak self] _ in
            self?.sampleSystemNow()
        }
    }

    func flushDNS() {
        if isDemo {
            localBusyKeys.insert("dns")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.localBusyKeys.remove("dns")
                self?.status = StatusMessage(text: "DNS cache cleared", kind: .success)
            }
            return
        }
        guard helper.isReady else {
            requireAdmin()
            return
        }
        guard !isBusy("dns") else { return }
        _ = send(HelperCommand(action: "flushDNS"), key: "dns")
    }

    func toggleSpotlight() {
        if isDemo {
            let message: String
            if demo.spotlightPausedUntil != nil {
                message = demo.resumeSpotlight()
            } else {
                message = demo.pauseSpotlight(seconds: SpotlightDefaults.autoResumeSeconds)
            }
            spotlightPausedUntil = demo.spotlightPausedUntil
            status = StatusMessage(text: message, kind: .success)
            recomputeFindings()
            return
        }

        guard helper.isReady else {
            requireAdmin()
            return
        }
        guard !isBusy("spotlight") else { return }

        if spotlightPausedUntil != nil {
            _ = send(HelperCommand(action: "spotlight", enabled: true), key: "spotlight")
        } else {
            let command = HelperCommand(
                action: "spotlight",
                enabled: false,
                autoResumeSeconds: SpotlightDefaults.autoResumeSeconds
            )
            _ = send(command, key: "spotlight") { [weak self] _ in
                self?.recomputeFindings()
            }
        }
    }

    func coolDown() {
        if isDemo {
            demoCoolDown()
            return
        }
        guard helper.isReady else {
            requireAdmin()
            return
        }
        guard !isBusy("cooldown") else { return }

        localBusyKeys.insert("cooldown")

        let purgeSent = send(HelperCommand(action: "purge"), key: "cooldown", announce: false) { [weak self] purgeResult in
            guard let self else { return }

            guard purgeResult.ok else {
                self.localBusyKeys.remove("cooldown")
                self.status = StatusMessage(text: purgeResult.message, kind: .error)
                return
            }

            if self.spotlightPausedUntil != nil {
                self.localBusyKeys.remove("cooldown")
                self.status = StatusMessage(text: "Cool down started · memory purged", kind: .success)
                self.sampleSystemNow()
                return
            }

            let command = HelperCommand(
                action: "spotlight",
                enabled: false,
                autoResumeSeconds: SpotlightDefaults.autoResumeSeconds
            )
            _ = self.send(command, key: "cooldown", announce: false) { [weak self] spotResult in
                guard let self else { return }
                self.localBusyKeys.remove("cooldown")

                if spotResult.ok, let until = self.spotlightPausedUntil {
                    self.status = StatusMessage(
                        text: "Cool down started · indexing paused until \(Fmt.clock(until))",
                        kind: .success
                    )
                } else {
                    self.status = StatusMessage(text: spotResult.message, kind: spotResult.ok ? .success : .error)
                }
                self.sampleSystemNow()
                self.recomputeFindings()
            }
        }

        if !purgeSent {
            localBusyKeys.remove("cooldown")
        }
    }

    // MARK: - Demo actions

    private func demoKill(_ finding: Finding) {
        localBusyKeys.insert("kill")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            let count = self.demo.kill(finding.targets)
            self.processes = self.demo.processes()
            self.localBusyKeys.remove("kill")
            self.status = StatusMessage(
                text: count == 1 ? "Stopped \(finding.title)" : "Stopped \(count) processes",
                kind: .success
            )
            if self.selectedFindingID == finding.id {
                self.selectedFindingID = nil
            }
            self.recomputeFindings()
        }
    }

    private func demoPurge() {
        guard !isBusy("purge") else { return }
        localBusyKeys.insert("purge")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
            guard let self else { return }
            let outcome = self.demo.purge()
            self.system = self.demo.system()
            self.localBusyKeys.remove("purge")
            self.status = StatusMessage(text: outcome.message, kind: .success)
            self.recomputeFindings()
        }
    }

    private func demoCoolDown() {
        guard !isBusy("cooldown") else { return }
        localBusyKeys.insert("cooldown")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { [weak self] in
            guard let self else { return }
            _ = self.demo.purge()
            self.system = self.demo.system()

            let message: String
            if self.demo.spotlightPausedUntil == nil {
                _ = self.demo.pauseSpotlight(seconds: SpotlightDefaults.autoResumeSeconds)
                self.spotlightPausedUntil = self.demo.spotlightPausedUntil
                let until = self.spotlightPausedUntil.map { Fmt.clock($0) } ?? "15 min"
                message = "Cool down started · indexing paused until \(until)"
            } else {
                message = "Cool down started · memory purged"
            }

            self.localBusyKeys.remove("cooldown")
            self.status = StatusMessage(text: message, kind: .success)
            self.recomputeFindings()
        }
    }

    // MARK: - Refresh

    func refreshNow() {
        if isDemo {
            demoTick()
            status = StatusMessage(text: "Telemetry refreshed", kind: .info)
            return
        }
        sampleSystemNow()
        status = StatusMessage(text: "Telemetry refreshed", kind: .info)
    }
}
