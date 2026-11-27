import Foundation
import Darwin

struct LaunchOptions {
    var socketPath: String
    var token: String
    var uid: uid_t
    var fake: Bool
}

func helperFail(_ message: String) -> Never {
    fputs("mactune-helper: \(message)\n", stderr)
    exit(2)
}

func parseOptions() -> LaunchOptions {
    var socketPath: String?
    var token: String?
    var uid = getuid()
    var fake = false

    var index = 1
    let arguments = CommandLine.arguments
    while index < arguments.count {
        let argument = arguments[index]
        switch argument {
        case "--socket":
            index += 1
            if index < arguments.count { socketPath = arguments[index] }
        case "--token":
            index += 1
            if index < arguments.count { token = arguments[index] }
        case "--uid":
            index += 1
            if index < arguments.count, let value = UInt32(arguments[index]) { uid = value }
        case "--fake":
            fake = true
        default:
            helperFail("unknown argument \(argument)")
        }
        index += 1
    }

    guard let socketPath, let token else {
        helperFail("--socket and --token are required")
    }
    guard socketPath.hasPrefix("/tmp/mactune-"), socketPath.hasSuffix(".sock") else {
        helperFail("socket path must live in /tmp")
    }
    guard token.count >= 16 else {
        helperFail("token is too short")
    }

    return LaunchOptions(socketPath: socketPath, token: token, uid: uid, fake: fake)
}

let options = parseOptions()
let runningAsRoot = geteuid() == 0

if !runningAsRoot && !options.fake {
    helperFail("administrator privileges are required")
}
if !runningAsRoot && options.uid != getuid() {
    helperFail("cannot change socket ownership without root")
}

signal(SIGPIPE, SIG_IGN)
signal(SIGTERM, SIG_IGN)
signal(SIGINT, SIG_IGN)
umask(0o077)

let spotlight = SpotlightController()
let server = HelperServer(
    socketPath: options.socketPath,
    token: options.token,
    expectedUID: options.uid,
    spotlight: spotlight
)

do {
    try server.start()
} catch {
    helperFail("\(error)")
}

let reader = PowerMetricsReader()
let sampler = ProcessSampler()
_ = sampler.sample()

let shutdownLock = NSLock()
var shuttingDown = false
var telemetryTimer: DispatchSourceTimer?
var signalSources: [DispatchSourceSignal] = []
let telemetryQueue = DispatchQueue(label: "com.mactune.telemetry")

func nowMilliseconds() -> UInt64 {
    UInt64(Date().timeIntervalSince1970 * 1000)
}

func performShutdown() {
    shutdownLock.lock()
    if shuttingDown {
        shutdownLock.unlock()
        return
    }
    shuttingDown = true
    shutdownLock.unlock()

    telemetryTimer?.cancel()
    telemetryTimer = nil
    reader.stop()
    spotlight.resumeSynchronously()
    server.stop()
    unlink(options.socketPath)
    usleep(120_000)
    exit(0)
}

server.onShutdownRequested = {
    // Let the success reply reach the app before the socket closes.
    DispatchQueue.global().asyncAfter(deadline: .now() + 0.20) {
        performShutdown()
    }
}

spotlight.onAutoResume = { message in
    let result = HelperResult(
        ok: true,
        message: message,
        output: nil,
        spotlightPausedUntil: 0
    )
    if let data = HelperJSON.line(result) {
        server.broadcast(data)
    }
}

var processTick = 0
let sampleTimer = DispatchSource.makeTimerSource(queue: telemetryQueue)
sampleTimer.schedule(deadline: .now() + 0.35, repeating: 2.0, leeway: .milliseconds(150))
sampleTimer.setEventHandler {
    processTick += 1
    let processes = sampler.sample()
    let snapshot = reader.snapshot
    let age = snapshot.updatedAt.map { Date().timeIntervalSince($0) } ?? .greatestFiniteMagnitude
    let smcOk = age < 6 && (snapshot.tempC != nil || snapshot.fanRpm != nil)

    let sample = HelperSample(
        ts: nowMilliseconds(),
        tempC: snapshot.tempC,
        fanRpm: snapshot.fanRpm,
        smcOk: smcOk,
        smcTs: snapshot.updatedAt.map { UInt64($0.timeIntervalSince1970 * 1000) },
        smcError: snapshot.error,
        procs: processes
    )

    if let data = HelperJSON.line(sample) {
        server.broadcast(data)
    }
}
sampleTimer.resume()
telemetryTimer = sampleTimer

let idleTimer = DispatchSource.makeTimerSource(queue: telemetryQueue)
idleTimer.schedule(deadline: .now() + 10, repeating: 10)
idleTimer.setEventHandler {
    if server.connectedClients == 0 && Date().timeIntervalSince(server.emptySince) > 90 {
        performShutdown()
    }
}
idleTimer.resume()

for signalNumber in [SIGTERM, SIGINT] {
    let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .main)
    source.setEventHandler {
        performShutdown()
    }
    source.resume()
    signalSources.append(source)
}

reader.start()

if !runningAsRoot {
    print("mactune-helper running in development mode without root")
}

dispatchMain()
