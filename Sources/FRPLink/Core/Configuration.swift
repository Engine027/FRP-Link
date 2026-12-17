import Darwin
import Foundation

struct ClientError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

enum ProxyType: String, Codable, CaseIterable, Identifiable {
    case tcp, udp, http, https
    var id: Self { self }
    var needsDomain: Bool { self == .http || self == .https }
    var title: String { rawValue.uppercased() }
}

struct Tunnel: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var kind: ProxyType = .tcp
    var localHost = "127.0.0.1"
    var localPort = ""
    var remote = ""
    var enabled = true

    var localAddress: String { endpoint(localHost, localPort) }
    func publicAddress(on host: String) -> String {
        switch kind {
        case .http: "http://\(remote)"
        case .https: "https://\(remote)"
        case .tcp, .udp: endpoint(host, remote)
        }
    }

    mutating func normalize() throws {
        name = name.trimmed
        guard !name.isEmpty, name.utf8.count <= 64,
              name.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) || "._-".unicodeScalars.contains($0) })
        else { throw ClientError("隧道名称可用中文、字母、数字、点、下划线和短横线，最多 64 字节。") }
        localHost = try validHost(localHost, label: "本地地址")
        localPort = try validPort(localPort, label: "本地端口")
        remote = try kind.needsDomain ? validHost(remote, label: "自定义域名", domainOnly: true)
                                      : validPort(remote, label: "远程端口")
    }
}

struct Server: Identifiable, Codable, Equatable {
    var id = UUID()
    var name = ""
    var host = ""
    var port = "7000"
    var credentialID: UUID?
    // Missing in older profiles: preserve whether a Token was already configured.
    var tokenEnabled: Bool?
    var trustedCAPath: String?
    // New profiles follow frpc's TLS default; missing fields preserve older profiles' verification.
    var allowUnverifiedTLS: Bool? = true
    var tunnels: [Tunnel] = []
    var connectOnLaunch = false

    var address: String { endpoint(host, port) }
    var enabled: [Tunnel] { tunnels.filter(\.enabled) }
    var activeCredentialID: UUID? { tokenEnabled == false ? nil : credentialID }
    var usesToken: Bool { activeCredentialID != nil }
    var verifiesServerCertificate: Bool { allowUnverifiedTLS != true }

    mutating func normalize() throws {
        guard tokenEnabled != true || credentialID != nil else {
            throw ClientError("请填写 Token，或关闭“使用 Token”。")
        }
        host = try validHost(host, label: "服务器地址")
        port = try validPort(port, label: "服务端口")
        name = name.trimmed.isEmpty ? host : name.trimmed
        guard name.count <= 253, name.rangeOfCharacter(from: .controlCharacters) == nil else {
            throw ClientError("请填写有效的服务器名称。")
        }
        if let trustedCAPath {
            guard !trustedCAPath.isEmpty, trustedCAPath.utf8.count <= 4096,
                  trustedCAPath.rangeOfCharacter(from: .controlCharacters) == nil else {
                throw ClientError("CA 证书路径无效。")
            }
        }
        var names = Set<String>(), routes = Set<String>(), ids = Set<UUID>()
        for i in tunnels.indices {
            try tunnels[i].normalize()
            let t = tunnels[i]
            guard ids.insert(t.id).inserted, names.insert(t.name).inserted else {
                throw ClientError("这台服务器已有同名隧道，请换一个名称。")
            }
            if t.enabled && !routes.insert("\(t.kind.rawValue)/\(t.remote)").inserted {
                throw ClientError("另一条已启用的 \(t.kind.title) 隧道正在使用该\(t.kind.needsDomain ? "域名" : "远程端口")。")
            }
        }
    }

    // The token itself only travels through the child's stdin. frpc reopens its config by path.
    func frpcConfiguration() throws -> Data {
        guard !enabled.isEmpty else { throw ClientError("请先添加并启用至少一条隧道。") }
        if verifiesServerCertificate, let trustedCAPath {
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: trustedCAPath, isDirectory: &isDirectory),
                  !isDirectory.boolValue, FileManager.default.isReadableFile(atPath: trustedCAPath) else {
                throw ClientError("无法读取选定的 CA 证书文件，请重新选择。")
            }
        }
        var auth: [String: Any] = ["method": "token"]
        if usesToken {
            auth["tokenSource"] = ["type": "file", "file": ["path": "/dev/stdin"]] as [String: Any]
        }
        let proxies = enabled.map { t -> [String: Any] in
            var values: [String: Any] = ["name": t.name, "type": t.kind.rawValue,
                                         "localIP": t.localHost, "localPort": Int(t.localPort)!]
            if t.kind.needsDomain { values["customDomains"] = [t.remote] }
            else { values["remotePort"] = Int(t.remote)! }
            return values
        }
        var tls: [String: Any] = ["enable": true, "useSystemCa": verifiesServerCertificate]
        if verifiesServerCertificate, let trustedCAPath { tls["trustedCaFile"] = trustedCAPath }
        let config: [String: Any] = [
            "serverAddr": host, "serverPort": Int(port)!, "loginFailExit": true,
            "auth": auth, "transport": ["tls": tls],
            "log": ["to": "console", "level": "info", "disablePrintColor": true] as [String: Any],
            "proxies": proxies
        ]
        return try JSONSerialization.data(withJSONObject: config, options: [.withoutEscapingSlashes])
    }
}

struct Library: Codable, Equatable {
    var servers: [Server] = []
    var selectedID: UUID?
    var selected: Server? { servers.first { $0.id == selectedID } }

    mutating func normalize() throws {
        guard Set(servers.map(\.id)).count == servers.count,
              servers.isEmpty ? selectedID == nil : selected != nil else {
            throw ClientError("服务器列表或当前选择无效。")
        }
        let keys = servers.compactMap(\.credentialID)
        guard Set(keys).count == keys.count else { throw ClientError("服务器凭据引用重复。") }
        for i in servers.indices { try servers[i].normalize() }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}

private func endpoint(_ host: String, _ port: String) -> String {
    host.contains(":") ? "[\(host)]:\(port)" : "\(host):\(port)"
}

private func validPort(_ string: String, label: String) throws -> String {
    let text = string.trimmed
    guard text.utf8.allSatisfy({ (48...57).contains($0) }), let port = UInt16(text), port > 0 else {
        throw ClientError("\(label)应为 1 到 65535 之间的整数。")
    }
    return String(port)
}

private func validHost(_ value: String, label: String, domainOnly: Bool = false) throws -> String {
    var host = value.trimmed.lowercased()
    if host.hasPrefix("["), host.hasSuffix("]"), host.contains(":") { host = String(host.dropFirst().dropLast()) }
    guard !host.isEmpty, host.utf8.count <= 253, !host.utf8.contains(0) else {
        throw ClientError("请填写有效的\(label)。")
    }
    var addr4 = in_addr(), addr6 = in6_addr()
    let ip = inet_pton(AF_INET, host, &addr4) == 1 || inet_pton(AF_INET6, host, &addr6) == 1
    if ip && !domainOnly { return host }
    let labels = host.split(separator: ".", omittingEmptySubsequences: false)
    guard !ip, !domainOnly || labels.count > 1, host.contains(where: { $0.isLetter }),
          labels.allSatisfy({ part in
              (1...63).contains(part.utf8.count) && part.first != "-" && part.last != "-" &&
              part.utf8.allSatisfy { (97...122).contains($0) || (48...57).contains($0) || $0 == 45 }
          }) else {
        throw ClientError("\(label)仅填写\(domainOnly ? "域名" : " IP 或域名")，不含协议、端口或路径。")
    }
    return host
}
