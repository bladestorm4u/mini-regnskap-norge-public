import Foundation
import Network
import UniformTypeIdentifiers

/// Loopback-only static assets. Ledger data travels exclusively through the WebKit message bridge.
final class ReactAssetServer {
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "no.local.miniregnskap.react-assets")
    private let root: URL
    private let token = UUID().uuidString
    private let lock = NSLock()
    private var documents: [String: URL] = [:]
    private(set) var origin: URL?
    init(root: URL) { self.root = root.standardizedFileURL }
    func start(_ ready: @escaping (Result<URL, Error>) -> Void) {
        do {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    guard let port = listener.port, let url = URL(string: "http://127.0.0.1:\(port.rawValue)/") else { return }
                    self.origin = url
                    DispatchQueue.main.async { ready(.success(url)) }
                case .failed(let error): DispatchQueue.main.async { ready(.failure(error)) }
                default: break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                connection.start(queue: self?.queue ?? .global())
                self?.receive(connection, accumulated: Data())
            }
            listener.start(queue: queue)
        } catch { ready(.failure(error)) }
    }
    func registerDocument(_ url: URL) -> String {
        let key = UUID().uuidString
        lock.lock(); documents[key] = url; lock.unlock()
        return origin!.appendingPathComponent("private/\(token)/\(key)").absoluteString
    }
    func clearDocuments() { lock.lock(); documents.removeAll(); lock.unlock() }
    private func receive(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] bytes, _, complete, error in
            guard let self else { connection.cancel(); return }
            var data = accumulated; if let bytes { data.append(bytes) }
            guard data.count <= 16384 else { connection.cancel(); return }
            if let request = String(data: data, encoding: .utf8), request.contains("\r\n\r\n") {
                let first = request.components(separatedBy: "\r\n")[0].split(separator: " ")
                guard first.count == 3, first[0] == "GET" else { self.respond(connection, status: "405 Method Not Allowed", bytes: Data(), mime: "text/plain"); return }
                let path = String(first[1]).components(separatedBy: "?")[0].removingPercentEncoding ?? ""
                let url: URL?
                if path.hasPrefix("/private/\(self.token)/") {
                    let key = String(path.dropFirst("/private/\(self.token)/".count))
                    self.lock.lock(); url = self.documents[key]; self.lock.unlock()
                } else {
                    let candidate = self.root.appendingPathComponent(path == "/" ? "index.html" : String(path.dropFirst())).standardizedFileURL.resolvingSymlinksInPath()
                    url = candidate.path.hasPrefix(self.root.resolvingSymlinksInPath().path + "/") ? candidate : nil
                }
                guard let url, let content = try? Data(contentsOf: url) else { self.respond(connection, status: "404 Not Found", bytes: Data(), mime: "text/plain"); return }
                let ext = url.pathExtension.lowercased()
                let mime = ["html":"text/html; charset=utf-8", "js":"application/javascript", "mjs":"application/javascript", "css":"text/css", "ttf":"font/ttf", "wasm":"application/wasm", "pdf":"application/pdf"][ext] ?? UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
                self.respond(connection, status: "200 OK", bytes: content, mime: mime)
            } else if complete || error != nil { connection.cancel() }
            else { self.receive(connection, accumulated: data) }
        }
    }
    private func respond(_ connection: NWConnection, status: String, bytes: Data, mime: String) {
        let headers = "HTTP/1.1 \(status)\r\nContent-Type: \(mime)\r\nContent-Length: \(bytes.count)\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(headers.utf8) + bytes, completion: .contentProcessed { _ in connection.cancel() })
    }
    deinit { listener?.cancel() }
}
