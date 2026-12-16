import Foundation

/// Owns exactly one child. The output reader drains the pipe before reporting termination.
@MainActor
final class ClientProcess {
    private let executable: URL
    private var child: Process?
    private var directory: URL?
    var onOutput: (([ClientMessage]) -> Void)?
    var onExit: ((Int32) -> Void)?

    init(executable: URL = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/frpc")) {
        self.executable = executable
    }

    func start(server: Server, token: String?) throws {
        guard child == nil else { throw ClientError("请先断开当前连接。") }
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            throw ClientError("未找到内置 frpc，请从打包后的 FRP Link.app 启动。")
        }
        guard (server.credentialID == nil) == (token == nil) else { throw ClientError("缺少对应的认证信息。") }
        let config = try server.frpcConfiguration()
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("FRPLink-\(UUID())", isDirectory: true)
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let path = temp.appendingPathComponent("frpc.json")
        do {
            try config.write(to: path)
            let process = Process()
            process.executableURL = executable
            process.arguments = ["-c", path.path]
            let input = Pipe(), output = Pipe()
            // The bounded token fits inside an empty pipe before spawn, including on failed launches.
            if let token { try input.fileHandleForWriting.write(contentsOf: Data(token.utf8)) }
            try input.fileHandleForWriting.close()
            process.standardInput = input.fileHandleForReading
            process.standardOutput = output
            process.standardError = output
            try process.run()
            try? input.fileHandleForReading.close()
            child = process
            directory = temp
            let reader = output.fileHandleForReading
            DispatchQueue.global(qos: .utility).async { [weak self] in
                func message(_ data: Data) -> ClientMessage {
                    ClientMessage(String(decoding: data, as: UTF8.self), token: token, configPath: path.path,
                                  privatePaths: server.trustedCAPath.map { [$0] } ?? [])
                }
                var buffer = Data()
                while true {
                    let chunk = reader.availableData
                    let eof = chunk.isEmpty
                    buffer.append(chunk)
                    var lines: [ClientMessage] = []
                    while let newline = buffer.firstIndex(of: 10) {
                        lines.append(message(buffer[..<newline]))
                        buffer.removeSubrange(...newline)
                    }
                    if eof || buffer.count > 65536 {
                        if !buffer.isEmpty { lines.append(eof ? message(buffer) : message(Data("[已省略超长日志]".utf8))) }
                        buffer.removeAll()
                    }
                    if !lines.isEmpty {
                        let batch = lines
                        DispatchQueue.main.async { [weak self] in
                            guard self?.child === process else { return }
                            self?.onOutput?(batch)
                        }
                    }
                    if eof { break }
                }
                process.waitUntilExit()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.child === process else { return }
                    self.cleanUp()
                    self.onExit?(process.terminationStatus)
                }
            }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    func stop() {
        guard let child, child.isRunning else { return }
        child.terminate()
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            if self?.child === child && child.isRunning { kill(child.processIdentifier, SIGKILL) }
        }
    }

    func shutdown() {
        guard let child else { return }
        if child.isRunning {
            child.terminate()
            for _ in 0..<30 where child.isRunning { Thread.sleep(forTimeInterval: 0.02) }
            if child.isRunning { kill(child.processIdentifier, SIGKILL) }
        }
        cleanUp()
    }

    private func cleanUp() {
        child = nil
        if let directory { try? FileManager.default.removeItem(at: directory) }
        directory = nil
    }
}
