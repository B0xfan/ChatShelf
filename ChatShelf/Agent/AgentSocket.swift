import AppKit
import Foundation

/// A Unix domain socket only this Mac user can open. The app listens; the CLI connects,
/// sends one JSON line and reads one JSON line back. It sits in the app's sandbox folder,
/// which the CLI shares because it is the same binary.
enum AgentSocket {
    static var standardPath: String { NSHomeDirectory() + "/agent.sock" }

    private static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw AgentError.invalid("socket path is too long (over 103 bytes): \(path)")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return address
    }

    // MARK: App side

    /// Starts listening and returns the socket, or -1. `handle` runs on the main actor for each request.
    @discardableResult
    static func listen(at path: String = standardPath, handle: @escaping @MainActor (Data) async -> Data) -> Int32 {
        // Never take the socket from another copy that still answers on it.
        if connects(path) {
            NSLog("Chat Shelf: another copy already answers agents on \(path)")
            return -1
        }
        unlink(path)
        let server = socket(AF_UNIX, SOCK_STREAM, 0)
        var address: sockaddr_un
        do {
            guard server >= 0 else { throw AgentError.invalid(String(cString: strerror(errno))) }
            address = try self.address(path)
        } catch {
            NSLog("Chat Shelf: agent socket could not be made on \(path): \((error as? AgentError)?.message ?? "\(error)")")
            if server >= 0 { close(server) }
            return -1
        }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, Darwin.listen(server, 16) == 0 else {
            NSLog("Chat Shelf: agent socket could not listen on \(path): \(String(cString: strerror(errno)))")
            close(server)
            return -1
        }
        chmod(path, 0o600)
        Thread.detachNewThread {
            while true {
                let client = accept(server, nil, nil)
                if client < 0 {
                    if errno == EBADF || errno == EINVAL { return } // closed by a test
                    if errno != EINTR && errno != ECONNABORTED { usleep(100_000) } // out of files: don't spin
                    continue
                }
                noSigPipe(client)
                Thread.detachNewThread { serve(client, handle: handle) }
            }
        }
        return server
    }

    private final class Box: @unchecked Sendable { var data = Data() }

    private static func serve(_ client: Int32, handle: @escaping @MainActor (Data) async -> Data) {
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        let request = readLine(client)
        let box = Box()
        let done = DispatchSemaphore(value: 0)
        Task { @MainActor in
            box.data = await handle(request)
            done.signal()
        }
        done.wait()
        write(client, box.data + Data("\n".utf8))
        close(client)
    }

    // MARK: CLI side

    /// Sends one request and returns the reply. Opens Chat Shelf in the background when it is not running,
    /// and then waits for WhatsApp to finish loading before giving up.
    static func send(_ request: Data, launch: Bool, path: String = standardPath, within seconds: Int = 60) throws -> Data {
        if let reply = try? exchange(request, path: path, within: seconds) { return reply }
        guard launch else { throw AgentError.unavailable("Chat Shelf is not running. Open it, or leave out --no-launch") }
        let bundle = AgentBinary.bundle
        guard bundle.pathExtension == "app" else { throw AgentError.unavailable("Chat Shelf is not running") }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        NSWorkspace.shared.openApplication(at: bundle, configuration: configuration) { _, _ in }
        var last: Data?
        for _ in 0..<150 {
            Thread.sleep(forTimeInterval: 0.2)
            guard let reply = try? exchange(request, path: path, within: seconds) else { continue }
            last = reply
            let error = (try? JSONSerialization.jsonObject(with: reply) as? JSONObject)?["error"] as? JSONObject
            if error?["code"] as? String != "not_ready" { return reply }
        }
        if let last { return last }
        throw AgentError.unavailable("Chat Shelf did not answer within 30 seconds")
    }

    private static func connects(_ path: String) -> Bool {
        let client = socket(AF_UNIX, SOCK_STREAM, 0)
        guard client >= 0, var address = try? address(path) else { return false }
        defer { close(client) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
    }

    /// A peer that hangs up early must not end the app (or the CLI) with SIGPIPE.
    private static func noSigPipe(_ socket: Int32) {
        var on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func exchange(_ request: Data, path: String, within seconds: Int = 60) throws -> Data {
        let client = socket(AF_UNIX, SOCK_STREAM, 0)
        guard client >= 0 else { throw AgentError.unavailable("no socket") }
        defer { close(client) }
        noSigPipe(client)
        var address = try address(path)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw AgentError.unavailable("not running") }
        write(client, request + Data("\n".utf8))
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        return readLine(client)
    }

    // MARK: Bytes

    private static func readLine(_ socket: Int32) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(socket, &buffer, buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
            if buffer[count - 1] == UInt8(ascii: "\n") { break }
        }
        return data
    }

    private static func write(_ socket: Int32, _ data: Data) {
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let sent = Darwin.write(socket, raw.baseAddress! + offset, raw.count - offset)
                if sent <= 0 { return }
                offset += sent
            }
        }
    }
}
