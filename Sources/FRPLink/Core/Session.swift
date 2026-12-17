import Foundation

enum Phase: Equatable {
    case offline, starting, online, reconnecting, stopping, failed

    var active: Bool { self != .offline && self != .failed }
    var title: String {
        switch self {
        case .offline: return "未连接"
        case .starting: return "连接中"
        case .online: return "已连接"
        case .reconnecting: return "重连中"
        case .stopping: return "断开中"
        case .failed: return "连接失败"
        }
    }
}

enum RouteStatus: Equatable { case ready, failed }

struct LogEntry: Identifiable {
    enum Level: String { case normal = "信息", warning = "警告", error = "错误" }
    let id = UUID()
    let date = Date()
    let level: Level
    let text: String
}

struct ClientMessage {
    enum Event {
        case connecting, online, loginError(String), route(String, RouteStatus), other
    }
    let event: Event
    let entry: LogEntry

    init(_ line: String, token: String?, configPath: String, privatePaths: [String] = []) {
        // Parse first so redaction never interferes with FRP status parsing.
        event = Self.parse(line, usingToken: token != nil)
        let level: LogEntry.Level = line.contains(" [E] ") ? .error : line.contains(" [W] ") ? .warning : .normal
        var text = line.replacingOccurrences(of: configPath, with: "frpc.json")
        if let token, !token.isEmpty { text = text.replacingOccurrences(of: token, with: "••••") }
        for path in privatePaths where !path.isEmpty { text = text.replacingOccurrences(of: path, with: "[CA 证书路径]") }
        entry = LogEntry(level: level, text: String(text.prefix(2048)))
    }

    private static func parse(_ line: String, usingToken: Bool) -> Event {
        if line.contains("[client/service.go:") {
            if line.contains("] login to server success,") { return .online }
            if line.hasSuffix("] try to connect to server...") { return .connecting }
            if line.contains("] connect to server error:") {
                if line.localizedCaseInsensitiveContains("invalid certificate subject name") ||
                    line.localizedCaseInsensitiveContains("doesn't contain any IP SANs") ||
                    line.localizedCaseInsensitiveContains("not valid for any names") {
                    return .loginError("服务器证书缺少有效的 IP 或域名名称。请为 frps 配置包含对应 SAN 的证书，或在“编辑服务器”关闭“验证服务端证书”。")
                }
                if line.localizedCaseInsensitiveContains("x509") || line.localizedCaseInsensitiveContains("certificate") || line.localizedCaseInsensitiveContains("unknown authority") {
                    return .loginError("服务器证书验证失败，请检查域名、证书链，或为服务器配置可信的 CA 证书。")
                }
                if line.localizedCaseInsensitiveContains("token in login doesn't match token from configuration") {
                    if usingToken {
                        return .loginError("Token 与服务端实际配置不匹配。请确认服务器地址和端口，并检查 frps 进程实际加载的 auth.token 或 auth.tokenSource。")
                    }
                    return .loginError("客户端未发送 Token，但服务端仍拒绝登录。请确认服务器地址和端口对应预期的 frps，并检查进程实际加载的 auth.token 或 auth.tokenSource；只有服务端确实配置了 Token 时，才需在客户端启用并填写一致的值。")
                }
                if line.localizedCaseInsensitiveContains("token") { return .loginError("服务端拒绝了登录认证，请检查服务器地址和 frps 实际加载的认证配置。") }
                if line.contains("connection refused") { return .loginError("服务器拒绝连接，请检查地址、端口和 frps 是否正在运行。") }
                if line.contains("no such host") { return .loginError("无法解析服务器域名，请检查地址。") }
                if line.contains("timeout") { return .loginError("连接超时，请检查网络和服务端口。") }
                return .loginError("无法连接服务器，详情见运行日志。")
            }
        } else if line.contains("[client/control.go:"),
                  let match = line.firstMatch(of: #/\[([^\[\]]+)\] start (proxy success|error:)/#) {
            return .route(String(match.1), match.2 == "proxy success" ? .ready : .failed)
        }
        return .other
    }
}

struct Session {
    var phase = Phase.offline
    var routes: [String: RouteStatus] = [:]
    var lastError: String?
    var logs: [LogEntry] = []
    var connectedAt: Date?

    mutating func log(_ text: String, level: LogEntry.Level = .normal) {
        append(LogEntry(level: level, text: text))
    }

    private mutating func append(_ entry: LogEntry) {
        logs.append(entry)
        if logs.count > 300 { logs.removeFirst(logs.count - 300) }
    }

    mutating func begin(_ server: Server) {
        phase = .starting
        routes = [:]
        lastError = nil
        connectedAt = nil
        log("正在连接 \(server.name)，已启用 \(server.enabled.count) 条隧道。")
        log(server.usesToken ? "使用已保存的 Token。" : "未使用 Token。")
        if !server.verifiesServerCertificate {
            log("TLS 传输加密，但不验证服务器身份。", level: .warning)
        }
    }

    mutating func receive(_ message: ClientMessage) {
        append(message.entry)
        guard phase.active, phase != .stopping else { return }
        switch message.event {
        case .online:
            phase = .online
            connectedAt = Date()
            lastError = nil
            routes = [:]
        case .connecting where phase == .online:
            phase = .reconnecting
            connectedAt = nil
            routes = [:]
        case .loginError(let message): lastError = message
        case .route(let name, let status) where phase == .online: routes[name] = status
        default: break
        }
    }

    mutating func finish(status: Int32) {
        let requested = phase == .stopping
        phase = requested ? .offline : .failed
        routes = [:]
        connectedAt = nil
        if requested { lastError = nil; log("已断开连接。") }
        else {
            let error = lastError ?? "frpc 意外退出（\(status)），请查看运行日志。"
            lastError = error
            log(error, level: .error)
        }
    }
}
