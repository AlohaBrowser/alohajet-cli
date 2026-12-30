import Foundation
#if canImport(Glibc)
import Glibc
#else
import Darwin
#endif

// A loopback HTTP server for the end-to-end test, in ~70 lines of POSIX sockets.
//
// The page under test cannot be a `file://` URL — the tools reject that scheme on
// purpose, and rightly — so an end-to-end run needs an origin. This writes a
// python3 script to a temp file and runs it; this package has no python dependency and
// should not acquire one to serve four hundred bytes of HTML.
//
// KNOWN CEILING: one connection at a time, no keep-alive, no MIME table. `init(html:)`
// answers every request with the same page, which is all most fixtures need; `init(page:)`
// picks the page by the request's path, for a test that needs two. A request's body is read
// before the answer, so a form posted to it loads the page again rather than a reset
// connection.
nonisolated final class LocalPageServer: @unchecked Sendable {
    private var listenFD: Int32 = -1
    private var thread: Thread?
    private let page: @Sendable (_ path: String) -> String
    private let pathsLock = NSLock()
    private var paths: [String] = []
    private(set) var port: Int = 0

    var url: String { "http://127.0.0.1:\(port)/" }

    init(html: String) {
        self.page = { _ in html }
    }

    /// Answers each request with `page(path)`: the request's path, query included. It runs on
    /// the server's thread, once per request, before the answer is sent.
    init(page: @escaping @Sendable (_ path: String) -> String) {
        self.page = page
    }

    /// The path, query included, of every request answered so far, in the order they came.
    var requestedPaths: [String] {
        pathsLock.lock()
        defer { pathsLock.unlock() }
        return paths
    }

    func start() throws {
        listenFD = socket(AF_INET, SOCK_STREAM_VALUE, 0)
        guard listenFD >= 0 else { throw Failure.socket(errno) }
        var yes: Int32 = 1
        setsockopt(listenFD, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))

        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0                      // let the kernel pick a free port
        address.sin_addr.s_addr = INADDR_LOOPBACK_BE
        #if canImport(Darwin)
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif

        let bound = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(listenFD, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0, listen(listenFD, 8) == 0 else {
            close(listenFD)
            throw Failure.bind(errno)
        }

        var actual = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        _ = withUnsafeMutablePointer(to: &actual) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(listenFD, $0, &length) }
        }
        port = Int(UInt16(bigEndian: actual.sin_port))

        let thread = Thread { [weak self] in self?.serve() }
        thread.name = "alohajet.test.http"
        thread.start()
        self.thread = thread
    }

    func stop() {
        let fd = listenFD
        listenFD = -1
        if fd >= 0 { close(fd) }
    }

    private func serve() {
        while listenFD >= 0 {
            let client = accept(listenFD, nil, nil)
            if client < 0 { return }              // the listener was closed: we are done
            let path = drainRequest(client) ?? "/"
            pathsLock.lock()
            paths.append(path)
            pathsLock.unlock()
            let body = Data(page(path).utf8)
            var header = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\n"
            header += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            let response = Data(header.utf8) + body
            response.withUnsafeBytes { buffer in
                var sent = 0
                while sent < buffer.count {
                    let wrote = send(client, buffer.baseAddress!.advanced(by: sent), buffer.count - sent, 0)
                    if wrote <= 0 { break }
                    sent += wrote
                }
            }
            close(client)
        }
    }

    /// Reads the headers to the blank line, then `Content-Length` more bytes, and discards them.
    /// Returns the path the request line asked for, or nil when the client sent no headers.
    private func drainRequest(_ client: Int32) -> String? {
        var raw = Data()
        var scratch = [UInt8](repeating: 0, count: 4096)
        func readMore() -> Int {
            let got = recv(client, &scratch, scratch.count, 0)
            if got > 0 { raw.append(contentsOf: scratch[0..<got]) }
            return got
        }
        let separator = Data("\r\n\r\n".utf8)
        while raw.range(of: separator) == nil { guard readMore() > 0 else { return nil } }
        let headEnd = raw.range(of: separator)!
        let headLines = String(decoding: raw[..<headEnd.lowerBound], as: UTF8.self)
            .components(separatedBy: "\r\n")
        // "GET /path?query HTTP/1.1"
        let requestLine = headLines.first?.split(separator: " ") ?? []
        let path = requestLine.count > 1 ? String(requestLine[1]) : "/"
        let length = headLines
            .first { $0.lowercased().hasPrefix("content-length:") }
            .flatMap { Int($0.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)) } ?? 0
        while raw.count - headEnd.upperBound < length { guard readMore() > 0 else { return path } }
        return path
    }

    enum Failure: Error { case socket(Int32), bind(Int32) }
}

#if canImport(Glibc)
private nonisolated let SOCK_STREAM_VALUE = Int32(SOCK_STREAM.rawValue)
#else
private nonisolated let SOCK_STREAM_VALUE = SOCK_STREAM
#endif
/// 127.0.0.1 in network byte order.
private nonisolated let INADDR_LOOPBACK_BE: in_addr_t = (127 << 24 | 1).bigEndian
