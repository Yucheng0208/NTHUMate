import Foundation

// MARK: - Static machine list (exported from apps/web/src/const/laundry-machines.ts)

struct LaundryCatalog: Decodable {
    struct Dorm: Decodable, Hashable { let zh: String; let en: String; let slug: String }
    struct Machine: Decodable, Hashable, Identifiable {
        let mac: String
        let type: String   // "washer" | "dryer"
        let number: Int
        let gender: String
        var id: String { mac }
        var isWasher: Bool { type == "washer" }
    }
    struct Area: Decodable, Hashable, Identifiable {
        let zh: String
        let en: String
        let dorm: String
        let slug: String
        let machines: [Machine]
        var id: String { slug }
        func name(_ l: ResolvedLanguage = currentLanguage) -> String { l == .en ? en : zh }
    }
    let dorms: [Dorm]
    let areas: [Area]

    static let shared: LaundryCatalog = {
        guard let url = Bundle.main.url(forResource: "laundry_machines", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let c = try? JSONDecoder().decode(LaundryCatalog.self, from: data) else { return LaundryCatalog(dorms: [], areas: []) }
        return c
    }()

    var allMACs: [String] { areas.flatMap { $0.machines.map(\.mac) } }
}

// MARK: - Status (port of apps/web/src/lib/laundry-status.ts)

struct LaundryStatus: Hashable {
    enum State: String {
        case available, paying, awaitingStart, running, paused, pickup, error, offline, unknown

        var label: String {
            switch self {
            case .available: return tr("可使用", "Available")
            case .paying: return tr("付款中", "Paying")
            case .awaitingStart: return tr("等待開始", "Starting")
            case .running: return tr("運轉中", "Running")
            case .paused: return tr("暫停", "Paused")
            case .pickup: return tr("待取衣", "Ready for pickup")
            case .error: return tr("故障", "Error")
            case .offline: return tr("離線", "Offline")
            case .unknown: return tr("未知", "Unknown")
            }
        }

        var colorHex: String {
            switch self {
            case .available: return "#43A047"
            case .running, .paying, .awaitingStart: return "#1E88E5"
            case .paused, .pickup: return "#FB8C00"
            case .error: return "#E53935"
            case .offline, .unknown: return "#9E9E9E"
            }
        }
    }

    let mac: String
    let state: State
    let main: Int
    let doorOpen: Bool
    let unavailable: Bool
    let ts: Double          // seconds
    let receivedAt: Date
    let timeLeft: Int?
    let totalTime: Int?

    init?(json: [String: Any], receivedAt: Date = .now) {
        guard let mac = json["mac"] as? String, let statusNum = json["status"] as? NSNumber else { return nil }
        let rawDouble = statusNum.doubleValue
        let isInteger = rawDouble == rawDouble.rounded()
        let raw = Int(rawDouble)
        self.mac = mac
        self.receivedAt = receivedAt
        ts = (json["ts"] as? NSNumber)?.doubleValue ?? receivedAt.timeIntervalSince1970
        timeLeft = (json["timeLeft"] as? NSNumber)?.intValue
        totalTime = (json["totalTime"] as? NSNumber)?.intValue
        if raw == -1 {
            state = .offline; main = -1; doorOpen = false; unavailable = false; return
        }
        guard isInteger else { state = .unknown; main = 0; doorOpen = false; unavailable = false; return }
        main = (raw >> 8) & 0xFF
        let sub = raw & 0xFF
        doorOpen = sub & 0x02 != 0
        unavailable = sub & 0x80 != 0
        switch main {
        case 0, 1: state = .available
        case 2: state = .paying
        case 4, 5: state = .awaitingStart
        case 8, 9, 10: state = .running
        case 11: state = .paused
        case 12: state = .pickup
        case 128: state = .error
        default: state = .unknown
        }
    }

    /// Remaining seconds; counts down only while actively running (main state 8).
    func remainingSeconds(now: Date = .now) -> Int? {
        guard (8...11).contains(main), let timeLeft else { return nil }
        guard main == 8 else { return max(0, timeLeft) }
        var reference = Date(timeIntervalSince1970: ts)
        if reference.timeIntervalSince(now) > 600 { reference = receivedAt }
        return max(0, timeLeft - Int(now.timeIntervalSince(reference)))
    }
}

// MARK: - Minimal MQTT 3.1.1 client over WebSocket (port of apps/web/src/lib/laundry-mqtt.ts)

@MainActor
final class LaundryLiveClient: ObservableObject {
    @Published private(set) var statuses: [String: LaundryStatus] = [:]
    @Published private(set) var connected = false
    @Published private(set) var lastError: String?

    private let url = URL(string: "wss://wipepay.com.tw:443/mqtt/")!
    private var task: URLSessionWebSocketTask?
    private var buffer = Data()
    private var pingTimer: Timer?
    private var attempt = 0
    private var wanted = false

    func start() {
        guard !wanted else { return }
        wanted = true
        connect()
    }

    func stop() {
        wanted = false
        pingTimer?.invalidate(); pingTimer = nil
        task?.cancel(with: .goingAway, reason: nil); task = nil
        connected = false
    }

    private func connect() {
        guard wanted else { return }
        buffer = Data()
        let t = URLSession.shared.webSocketTask(with: url, protocols: ["mqtt"])
        task = t
        t.resume()
        let clientID = "nthumate-" + (0..<8).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        send(Self.connectPacket(clientID: clientID))
        receive()
    }

    private func scheduleReconnect() {
        connected = false
        pingTimer?.invalidate(); pingTimer = nil
        task?.cancel(); task = nil
        guard wanted else { return }
        let delay = min(30, pow(2, Double(attempt)))
        attempt += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.connect() }
    }

    private func send(_ data: Data) {
        task?.send(.data(data)) { [weak self] error in
            if let error { Task { @MainActor in self?.lastError = error.localizedDescription } }
        }
    }

    private func receive() {
        task?.receive { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                switch result {
                case .failure(let error):
                    self.lastError = error.localizedDescription
                    self.scheduleReconnect()
                case .success(let message):
                    switch message {
                    case .data(let d): self.buffer.append(d)
                    case .string(let s): self.buffer.append(Data(s.utf8))
                    @unknown default: break
                    }
                    self.drain()
                    self.receive()
                }
            }
        }
    }

    /// Parses every complete MQTT packet in the buffer.
    private func drain() {
        while buffer.count >= 2 {
            let bytes = [UInt8](buffer)
            let header = bytes[0]
            var multiplier = 1, remaining = 0, i = 1
            var complete = false
            while i < bytes.count && i <= 4 {
                let b = Int(bytes[i])
                remaining += (b & 0x7F) * multiplier
                multiplier *= 128
                i += 1
                if b & 0x80 == 0 { complete = true; break }
            }
            guard complete, bytes.count >= i + remaining else { return }
            let body = Array(bytes[i..<(i + remaining)])
            buffer.removeFirst(i + remaining)
            handle(type: header >> 4, flags: header & 0x0F, body: body)
        }
    }

    private func handle(type: UInt8, flags: UInt8, body: [UInt8]) {
        switch type {
        case 2: // CONNACK
            guard body.count >= 2, body[1] == 0 else { lastError = "CONNACK refused"; scheduleReconnect(); return }
            connected = true
            attempt = 0
            lastError = nil
            let macs = LaundryCatalog.shared.allMACs
            for (n, chunk) in stride(from: 0, to: macs.count, by: 40).map({ Array(macs[$0..<min($0 + 40, macs.count)]) }).enumerated() {
                send(Self.subscribePacket(id: UInt16(n + 1), topics: chunk.map { "machine/\($0)/status/#" }))
            }
            pingTimer?.invalidate()
            pingTimer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.send(Data([0xC0, 0x00])) }
            }
        case 3: // PUBLISH
            guard body.count >= 2 else { return }
            let topicLen = Int(body[0]) << 8 | Int(body[1])
            guard body.count >= 2 + topicLen else { return }
            let topic = String(decoding: body[2..<(2 + topicLen)], as: UTF8.self)
            var offset = 2 + topicLen
            if (flags >> 1) & 0x03 > 0 { offset += 2 }   // packet identifier for QoS > 0
            guard offset <= body.count, topic.hasPrefix("machine/"),
                  topic.replacingOccurrences(of: "/status/", with: "/status").hasSuffix("/status") else { return }
            let payload = Data(body[offset...])
            guard let json = try? JSONSerialization.jsonObject(with: payload) as? [String: Any],
                  let status = LaundryStatus(json: json) else { return }
            if let old = statuses[status.mac], old.ts > status.ts { return }
            statuses[status.mac] = status
        default:
            break // SUBACK, PINGRESP
        }
    }

    private static func encodeLength(_ n: Int) -> [UInt8] {
        var x = n, out: [UInt8] = []
        repeat {
            var b = UInt8(x % 128); x /= 128
            if x > 0 { b |= 0x80 }
            out.append(b)
        } while x > 0
        return out
    }

    private static func string(_ s: String) -> [UInt8] {
        let u = Array(s.utf8)
        return [UInt8(u.count >> 8), UInt8(u.count & 0xFF)] + u
    }

    static func connectPacket(clientID: String) -> Data {
        let variable: [UInt8] = string("MQTT") + [0x04, 0x02, 0x00, 0x3C]
        let payload = string(clientID)
        let body = variable + payload
        return Data([0x10] + encodeLength(body.count) + body)
    }

    static func subscribePacket(id: UInt16, topics: [String]) -> Data {
        var body: [UInt8] = [UInt8(id >> 8), UInt8(id & 0xFF)]
        for t in topics { body += string(t) + [0x00] }
        return Data([0x82] + encodeLength(body.count) + body)
    }
}
