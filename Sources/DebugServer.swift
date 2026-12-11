import Foundation
import Network
import Darwin

final class DebugServer {
    static let shared = DebugServer()

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "cloudmusic.debug")

    var address: String {
        if let ip = Self.localIPv4() {
            return "http://\(ip):8899"
        }
        return "http://本机IP:8899"
    }

    func start() {
        guard listener == nil else { return }
        do {
            let parameters = NWParameters.tcp
            parameters.allowLocalEndpointReuse = true
            guard let port = NWEndpoint.Port(rawValue: 8899) else { return }
            let newListener = try NWListener(using: parameters, on: port)
            newListener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            newListener.start(queue: queue)
            listener = newListener
        } catch {
            print("DebugServer start failed: \(error)")
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, _, _ in
            let path = Self.parsePath(data)
            if path.hasPrefix("/probe") {
                Task {
                    let body = await Probe.run()
                    DispatchQueue.main.async {
                        Self.send(body, on: connection)
                    }
                }
            } else {
                DispatchQueue.main.async {
                    let body = self?.response(for: path) ?? "{}"
                    Self.send(body, on: connection)
                }
            }
        }
    }

    private static func parsePath(_ data: Data?) -> String {
        guard let data = data, let text = String(data: data, encoding: .utf8) else { return "/" }
        let parts = text.split(separator: " ")
        guard parts.count >= 2 else { return "/" }
        return String(parts[1])
    }

    private static func send(_ body: String, on connection: NWConnection) {
        let payload = Data(body.utf8)
        var header = "HTTP/1.1 200 OK\r\n"
        header += "Content-Type: application/json; charset=utf-8\r\n"
        header += "Access-Control-Allow-Origin: *\r\n"
        header += "Content-Length: \(payload.count)\r\n"
        header += "Connection: close\r\n\r\n"
        var response = Data(header.utf8)
        response.append(payload)
        connection.send(content: response, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func response(for path: String) -> String {
        let library = LibraryStore.shared
        let session = SessionStore.shared
        let player = PlayerManager.shared
        var payload: [String: Any] = [
            "loggedIn": session.hasSession,
            "cookieCount": session.cookies.count,
            "scanning": library.isScanning,
            "folders": library.scannedFolders,
            "songs": library.songs.count,
            "status": library.status,
            "playing": player.current?.displayTitle ?? "",
            "isPlaying": player.isPlaying,
            "error": player.errorMessage ?? "",
            "stream": player.streamDiagnostics(),
            "sample": library.songs.prefix(20).map { "\($0.displayArtist) - \($0.displayTitle)" }
        ]
        if path.hasPrefix("/songs") {
            payload["list"] = library.songs.prefix(500).map { "\($0.displayArtist) - \($0.displayTitle)" }
        }
        if path.hasPrefix("/player") {
            payload["progress"] = player.progress
            payload["duration"] = player.duration
        }
        let data = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data()
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    static func localIPv4() -> String? {
        var result: String?
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0 else { return nil }
        defer { freeifaddrs(pointer) }
        var current = pointer
        while let item = current {
            let interface = item.pointee
            if let address = interface.ifa_addr, address.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: interface.ifa_name)
                if name == "en0" {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        result = String(cString: host)
                    }
                }
            }
            current = interface.ifa_next
        }
        return result
    }
}
