import Foundation
import CryptoKit

typealias OBSData = [String: Any]

/// This client only talks to the user's local OBS instance. Never follow a
/// redirect to another host, persist the challenge response, or replay commands.
private final class LocalOnly: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask,
                    willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest,
                    completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}

/// One connection attempt. The controller creates a new link for each retry.
@MainActor
final class OBSLink {
    typealias Completion = (_ ok: Bool, _ response: OBSData) -> Void
    var onReady: () -> Void = {}
    var onEvent: (String, OBSData) -> Void = { _, _ in }
    var onClose: (_ reason: String, _ retry: Bool) -> Void = { _, _ in }

    private var session: URLSession?
    private var socket: URLSessionWebSocketTask?
    private var waiting: [String: (sent: Double, completion: Completion, cancel: (() -> Void)?)] = [:]
    private var sending: Task<Void, Never>?
    private var started = 0.0
    private var identified = false
    private var wantsMeter = false
    private var password = ""

    private var subscriptions: Int {
        // Inputs, Outputs and optionally Filters and InputVolumeMeters (20 Hz).
        (1 << 3) | (1 << 6) | (wantsMeter ? (1 << 5) | (1 << 16) : 0)
    }

    func open(port: Int, password: String, meter: Bool) {
        guard let url = URL(string: "ws://127.0.0.1:\(port)/") else { return }
        self.password = password
        wantsMeter = meter
        let config = URLSessionConfiguration.ephemeral
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.connectionProxyDictionary = [:]
        let session = URLSession(configuration: config, delegate: LocalOnly(), delegateQueue: nil)
        self.session = session
        let socket = session.webSocketTask(with: url, protocols: ["obswebsocket.json"])
        self.socket = socket
        started = ProcessInfo.processInfo.systemUptime
        socket.resume()
        Task { [weak self] in
            do {
                while self?.socket === socket {
                    let message = try await socket.receive()
                    guard self?.socket === socket else { return }
                    let data: Data
                    switch message {
                    case .string(let text): data = Data(text.utf8)
                    case .data(let binary): data = binary
                    @unknown default:
                        self?.close("Unsupported OBS message", retry: false)
                        return
                    }
                    self?.receive(data)
                }
            } catch {
                self?.transportError()
            }
        }
    }

    func close(_ reason: String? = nil, retry: Bool = true) {
        guard let socket else { return }
        self.socket = nil
        password = ""
        socket.cancel(with: .goingAway, reason: nil)
        session?.invalidateAndCancel()
        session = nil
        sending = nil
        for pending in waiting.values { pending.cancel?() }
        waiting.removeAll()
        if let reason { onClose(reason, retry) }
    }

    private func transportError() {
        // URLSession represents application close codes differently between OS versions.
        switch socket?.closeCode.rawValue {
        case 4009: close("Incorrect OBS password. Reconnect to try again.", retry: false)
        case 4010, 4012: close("Use OBS WebSocket 5.x", retry: false)
        default: close("Check OBS WebSocket and port")
        }
    }

    func checkTimeout(_ now: Double) {
        if (!identified && now - started > 7) || waiting.values.contains(where: { now - $0.sent > 5 }) {
            close("OBS timed out")
        }
    }

    func meter(_ enable: Bool) {
        guard enable != wantsMeter else { return }
        wantsMeter = enable
        if identified { send(3, ["eventSubscriptions": subscriptions]) }
    }

    func request(_ type: String, _ fields: OBSData = [:], cancel: (() -> Void)? = nil, completion: @escaping Completion) {
        guard identified, socket != nil else { cancel?(); return }
        let id = UUID().uuidString
        waiting[id] = (ProcessInfo.processInfo.systemUptime, completion, cancel)
        send(6, ["requestType": type, "requestId": id, "requestData": fields])
    }

    func response(_ type: String, _ fields: OBSData) async -> OBSData? {
        await withCheckedContinuation { reply in
            request(type, fields, cancel: { reply.resume(returning: nil) }) { ok, data in
                reply.resume(returning: ok ? data : nil)
            }
        }
    }

    private func send(_ op: Int, _ payload: OBSData) {
        guard let socket,
              let data = try? JSONSerialization.data(withJSONObject: ["op": op, "d": payload]),
              let json = String(data: data, encoding: .utf8) else { return }
        // Rapidly switching inputs can queue two opposite subscriptions.
        // The socket must see them in the same order as the UI.
        let previous = sending
        sending = Task { [weak self] in
            await previous?.value
            guard self?.socket === socket else { return }
            do { try await socket.send(.string(json)) }
            catch { self?.transportError() }
        }
    }

    private func receive(_ data: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: data) as? OBSData,
              let op = message["op"] as? Int,
              let body = message["d"] as? OBSData else {
            close("Invalid response. Check the OBS port.", retry: false)
            return
        }
        switch op {
        case 0 where !identified:
            var fields = ["rpcVersion": 1, "eventSubscriptions": subscriptions] as OBSData
            if let auth = body["authentication"] as? OBSData {
                guard let salt = auth["salt"] as? String, let challenge = auth["challenge"] as? String,
                      !password.isEmpty else {
                    close("Enter your OBS WebSocket password", retry: false)
                    return
                }
                func digest(_ value: String) -> String {
                    Data(SHA256.hash(data: Data(value.utf8))).base64EncodedString()
                }
                fields["authentication"] = digest(digest(password + salt) + challenge)
            }
            password = ""
            send(1, fields)
        case 2:
            guard !identified else { return } // Reidentify also yields Identified
            identified = true
            onReady()
        case 5 where identified:
            if let event = body["eventType"] as? String {
                onEvent(event, body["eventData"] as? OBSData ?? [:])
            }
        case 7 where identified:
            guard let id = body["requestId"] as? String,
                  let pending = waiting.removeValue(forKey: id) else { return }
            let status = body["requestStatus"] as? OBSData
            pending.completion(status?["result"] as? Bool == true, body["responseData"] as? OBSData ?? [:])
        default: break
        }
    }
}
