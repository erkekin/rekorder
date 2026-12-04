import Foundation

private enum SocketIO {
    static let maxMessageBytes = 64 * 1024

    static func makeAddress(path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw ControlError.socketPathTooLong(path)
        }
        withUnsafeMutableBytes(of: &address.sun_path) { buffer in
            buffer.copyBytes(from: bytes)
        }
        return address
    }

    static func withSockaddr<Result>(
        _ address: sockaddr_un,
        _ body: (UnsafePointer<sockaddr>, socklen_t) -> Result
    ) -> Result {
        var address = address
        return withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                body($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
    }

    static func configure(_ fd: Int32, timeout: TimeInterval) {
        var noSigPipe: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
        var time = timeval(tv_sec: Int(timeout), tv_usec: Int32((timeout - floor(timeout)) * 1_000_000))
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &time, socklen_t(MemoryLayout<timeval>.size))
    }

    static func readLine(from fd: Int32) -> Data? {
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while data.count < maxMessageBytes {
            let count = read(fd, &chunk, chunk.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { break }
            data.append(contentsOf: chunk[0..<count])
            if let newline = data.firstIndex(of: UInt8(ascii: "\n")) {
                return data.prefix(upTo: newline)
            }
        }
        return data.isEmpty ? nil : data
    }

    static func writeLine<Value: Encodable>(_ value: Value, to fd: Int32) -> Bool {
        guard var data = try? JSONEncoder().encode(value) else { return false }
        data.append(UInt8(ascii: "\n"))
        return data.withUnsafeBytes { buffer -> Bool in
            var offset = 0
            while offset < buffer.count {
                let written = write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                if written < 0, errno == EINTR { continue }
                guard written > 0 else { return false }
                offset += written
            }
            return true
        }
    }
}

public final class ControlServer: @unchecked Sendable {
    public typealias Handler = @Sendable (ControlRequest) async -> ControlResponse

    private let path: String
    private let handler: Handler
    private let queue = DispatchQueue(label: "com.rekorder.control-server")
    private var source: DispatchSourceRead?

    public init(path: String = ControlSocketPath.default, handler: @escaping Handler) {
        self.path = path
        self.handler = handler
    }

    deinit {
        stop()
    }

    public func start() throws {
        guard source == nil else { return }

        try FileManager.default.createDirectory(
            at: URL(fileURLWithPath: path).deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        if FileManager.default.fileExists(atPath: path) {
            if (try? ControlClient.send(ControlRequest(command: .status), socketPath: path, timeout: 1)) != nil {
                throw ControlError.alreadyRunning
            }
            unlink(path)
        }

        let address = try SocketIO.makeAddress(path: path)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ControlError.system("socket", errno) }

        guard SocketIO.withSockaddr(address, { bind(fd, $0, $1) }) == 0 else {
            let code = errno
            close(fd)
            throw code == EPERM ? ControlError.notPermitted : ControlError.system("bind", code)
        }
        chmod(path, 0o600)
        guard listen(fd, 8) == 0 else {
            let code = errno
            close(fd)
            unlink(path)
            throw ControlError.system("listen", code)
        }
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptConnections(on: fd)
        }
        source.setCancelHandler {
            close(fd)
        }
        source.resume()
        self.source = source
    }

    public func stop() {
        guard let source else { return }
        source.cancel()
        self.source = nil
        unlink(path)
    }

    private func acceptConnections(on listenFD: Int32) {
        while true {
            let client = accept(listenFD, nil, nil)
            guard client >= 0 else { return }
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            SocketIO.configure(client, timeout: 5)

            let handler = self.handler
            DispatchQueue.global(qos: .userInitiated).async {
                guard let line = SocketIO.readLine(from: client),
                      let request = try? JSONDecoder().decode(ControlRequest.self, from: line) else {
                    _ = SocketIO.writeLine(ControlResponse(ok: false, message: "Unrecognised request."), to: client)
                    close(client)
                    return
                }
                Task {
                    let response = await handler(request)
                    _ = SocketIO.writeLine(response, to: client)
                    close(client)
                }
            }
        }
    }
}

public enum ControlClient {
    public static func send(
        _ request: ControlRequest,
        socketPath: String = ControlSocketPath.default,
        timeout: TimeInterval = 10
    ) throws -> ControlResponse {
        let address = try SocketIO.makeAddress(path: socketPath)
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw ControlError.system("socket", errno) }
        defer { close(fd) }
        SocketIO.configure(fd, timeout: timeout)

        guard SocketIO.withSockaddr(address, { connect(fd, $0, $1) }) == 0 else {
            let code = errno
            if [ENOENT, ECONNREFUSED, ENOTSOCK, ENOTDIR].contains(code) {
                throw ControlError.notRunning
            }
            throw code == EPERM ? ControlError.notPermitted : ControlError.system("connect", code)
        }
        guard SocketIO.writeLine(request, to: fd) else {
            throw ControlError.system("write", errno)
        }
        guard let line = SocketIO.readLine(from: fd),
              let response = try? JSONDecoder().decode(ControlResponse.self, from: line) else {
            throw ControlError.invalidMessage
        }
        return response
    }
}
