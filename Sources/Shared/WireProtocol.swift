import Foundation

/// One process as sampled by the privileged helper.
struct WireProcess: Codable, Identifiable, Equatable {
    var pid: Int32
    var ppid: Int32
    var uid: UInt32
    var cpu: Double
    var rss: UInt64
    var threads: Int32
    var name: String
    var path: String

    var id: Int32 { pid }
    var runsAsRoot: Bool { uid == 0 }
}

struct KillTarget: Codable, Equatable {
    var pid: Int32
    var expectedName: String
}

struct HelperSample: Codable {
    var type: String = "sample"
    var ts: UInt64
    var tempC: Double?
    var fanRpm: Int?
    var smcOk: Bool
    var smcTs: UInt64?
    var smcError: String?
    var procs: [WireProcess]
}

struct HelperHello: Codable {
    var type: String
    var version: Int
    var helperPid: Int32
    var isRoot: Bool
}

struct HelperResult: Codable {
    var type: String = "result"
    var id: Int? = nil
    var ok: Bool = true
    var message: String = ""
    var output: String? = nil
    var reclaimedBytes: UInt64? = nil
    var spotlightPausedUntil: UInt64? = nil
}

struct HelperCommand: Codable {
    var id: Int? = nil
    var action: String
    var enabled: Bool? = nil
    var autoResumeSeconds: Int? = nil
    var targets: [KillTarget]? = nil
    var confirmRoot: Bool? = nil
}

enum HelperJSON {
    static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = []
        return encoder
    }()

    static func decode<T: Decodable>(_ type: T.Type, from data: Data) -> T? {
        try? JSONDecoder().decode(type, from: data)
    }

    static func line<T: Encodable>(_ value: T) -> Data? {
        guard var data = try? encoder.encode(value) else { return nil }
        data.append(0x0A)
        return data
    }

    static func type(of data: Data) -> String? {
        guard
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let type = object["type"] as? String
        else { return nil }
        return type
    }
}

enum HelperSocket {
    static let protocolVersion = 1
}

enum SpotlightDefaults {
    static let autoResumeSeconds = 15 * 60
    static let maximumSeconds = 60 * 60
}
