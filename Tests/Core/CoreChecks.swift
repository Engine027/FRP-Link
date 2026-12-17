import Foundation

@main
struct CoreChecks {
    static func main() {
        do {
            try testConfiguration()
            try testTokenSelection()
            try testTLSVerification()
            try testValidation()
            testConnectionEvents()
            try testLibraryFile()
            print("PASS configuration generation and secret isolation")
            print("PASS optional Token selection, saved credentials, and legacy profiles")
            print("PASS encrypted TLS defaults, optional verification, legacy profiles, and CA restoration")
            print("PASS host, port, domain, and tunnel conflict validation")
            print("PASS FRP login, proxy, reconnect, and token-redaction events")
            print("PASS atomic server-library persistence and round-trip")
        } catch {
            fputs("FAIL \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }

    static func testConfiguration() throws {
        let tokenMarker = UUID()
        let disabled = Tunnel(name: "停用", localPort: "1234", remote: "6200", enabled: false)
        let tcp = Tunnel(name: "测试-tcp", localPort: "8080", remote: "6200")
        let web = Tunnel(name: "web", kind: .http, localPort: "80", remote: "demo.test")
        var server = Server(name: "开发服务器", host: "2001:db8::1", port: "7000", credentialID: tokenMarker, allowUnverifiedTLS: false,
                            tunnels: [tcp, web, disabled])
        try server.normalize()
        let caURL = FileManager.default.temporaryDirectory.appendingPathComponent("FRPLink-test-ca-\(UUID()).pem")
        try Data("test CA fixture".utf8).write(to: caURL)
        defer { try? FileManager.default.removeItem(at: caURL) }
        server.trustedCAPath = caURL.path
        let data = try server.frpcConfiguration()
        let json = try JSONSerialization.jsonObject(with: data) as! [String: Any]
        try expect(json["serverAddr"] as? String == "2001:db8::1", "IPv6 host should remain bare in frpc JSON")
        try expect(json["serverPort"] as? Int == 7000, "server port should serialize as an integer")
        try expect(json["loginFailExit"] as? Bool == true, "first-login failure should stop")
        let transport = json["transport"] as! [String: Any]
        let tls = transport["tls"] as! [String: Any]
        try expect(tls["enable"] as? Bool == true && tls["useSystemCa"] as? Bool == true, "TLS encryption and system CA verification should be enabled")
        try expect(tls["trustedCaFile"] as? String == caURL.path, "optional custom CA should be trusted alongside system roots")
        let auth = json["auth"] as! [String: Any]
        try expect(((auth["tokenSource"] as! [String: Any])["file"] as! [String: Any])["path"] as? String == "/dev/stdin",
                   "the config should point to the frpc stdin token source")
        let proxies = json["proxies"] as! [[String: Any]]
        try expect(proxies.count == 2, "disabled tunnels must not start")
        try expect(proxies[0]["remotePort"] as? Int == 6200, "remote port should be an integer")
        try expect(proxies[1]["customDomains"] as? [String] == ["demo.test"], "HTTP proxy should use a custom domain")
        try expect(web.publicAddress(on: server.host) == "http://demo.test", "HTTP copy address should include its scheme")
        var secure = Tunnel(name: "secure", kind: .https, localPort: "443", remote: "demo.test")
        try secure.normalize()
        try expect(secure.publicAddress(on: server.host) == "https://demo.test", "HTTPS copy address should include its scheme")
        let text = String(decoding: data, as: UTF8.self)
        try expect(!text.contains(tokenMarker.uuidString), "config generation must not embed the keychain identifier or token")
        try expect(!text.contains("/Users/"), "config should not include a user-specific file path")
        server.trustedCAPath = "/path/that/does/not/exist/frp-link-test-ca.pem"
        try expectThrows("a deleted custom CA certificate") { _ = try server.frpcConfiguration() }

        var noAuth = Server(name: "No auth", host: "localhost", port: "7000",
                            tunnels: [Tunnel(name: "tcp", localPort: "22", remote: "6022")])
        try noAuth.normalize()
        let noAuthJSON = try JSONSerialization.jsonObject(with: noAuth.frpcConfiguration()) as! [String: Any]
        let noAuthValues = noAuthJSON["auth"] as! [String: Any]
        try expect(noAuthValues["tokenSource"] == nil, "no stored token should not read stdin")
    }

    static func testTLSVerification() throws {
        var server = Server(name: "TLS", host: "127.0.0.1", tunnels: [
            Tunnel(name: "test", localPort: "18765", remote: "28080")
        ])
        try expect(!server.verifiesServerCertificate, "new profiles must default to encrypted TLS without certificate verification")
        let initial = try JSONSerialization.jsonObject(with: server.frpcConfiguration()) as! [String: Any]
        let initialTLS = (initial["transport"] as! [String: Any])["tls"] as! [String: Any]
        try expect(initialTLS["enable"] as? Bool == true && initialTLS["useSystemCa"] as? Bool == false && initialTLS["trustedCaFile"] == nil,
                   "default frpc configuration must keep encryption and skip all certificate verification sources")
        let defaultSaved = try JSONDecoder().decode(Server.self, from: JSONEncoder().encode(server))
        try expect(defaultSaved == server && !defaultSaved.verifiesServerCertificate, "new-profile defaults must survive saving and reloading")
        server.allowUnverifiedTLS = nil
        let legacy = try JSONEncoder().encode(server)
        try expect(!String(decoding: legacy, as: UTF8.self).contains("allowUnverifiedTLS"), "old profiles have no compatibility setting")
        let restored = try JSONDecoder().decode(Server.self, from: legacy)
        try expect(restored.verifiesServerCertificate, "old profiles must continue verifying certificates")
        server.trustedCAPath = "/missing/frp-link-test-ca.pem"
        try expectThrows("strict mode requires the selected CA") { _ = try server.frpcConfiguration() }
        server.allowUnverifiedTLS = true
        let json = try JSONSerialization.jsonObject(with: server.frpcConfiguration()) as! [String: Any]
        let tls = (json["transport"] as! [String: Any])["tls"] as! [String: Any]
        try expect(tls["enable"] as? Bool == true, "compatibility mode must keep TLS encryption enabled")
        try expect(tls["useSystemCa"] as? Bool == false && tls["trustedCaFile"] == nil, "compatibility mode must omit all verification sources, including an old CA path")
        let saved = try JSONDecoder().decode(Server.self, from: JSONEncoder().encode(server))
        try expect(saved == server && !saved.verifiesServerCertificate, "disabled verification must persist across restarts")
        var session = Session()
        session.begin(server)
        try expect(session.logs.contains { $0.level == .warning && $0.text.contains("不验证服务器身份") }, "compatibility connections must log their verification status")
        server.allowUnverifiedTLS = nil
        try expect(server.verifiesServerCertificate, "legacy verification must remain enabled")
        try expectThrows("restored strict mode must require the retained CA path") { _ = try server.frpcConfiguration() }
        server.trustedCAPath = nil
        server.allowUnverifiedTLS = false
        let strict = try JSONSerialization.jsonObject(with: server.frpcConfiguration()) as! [String: Any]
        try expect(((strict["transport"] as! [String: Any])["tls"] as! [String: Any])["useSystemCa"] as? Bool == true, "explicit false must also keep strict verification")
        let strictSaved = try JSONDecoder().decode(Server.self, from: JSONEncoder().encode(server))
        try expect(strictSaved == server && strictSaved.verifiesServerCertificate, "optional verification must survive saving and reloading")
    }

    static func testTokenSelection() throws {
        var server = Server(name: "No Token", host: "127.0.0.1", tunnels: [
            Tunnel(name: "test", localPort: "18765", remote: "28080")
        ])
        try expect(!server.usesToken && server.activeCredentialID == nil, "new profiles must not use a Token")
        server.tokenEnabled = true
        try expectThrows("enabled Token without a stored credential") { try server.normalize() }
        server.credentialID = UUID()
        try server.normalize()
        try expect(server.activeCredentialID == server.credentialID, "enabled Token must select the stored credential")
        server.tokenEnabled = nil
        let legacy = try JSONEncoder().encode(server)
        try expect(!String(decoding: legacy, as: UTF8.self).contains("tokenEnabled"), "legacy profiles have no Token switch")
        let restored = try JSONDecoder().decode(Server.self, from: legacy)
        try expect(restored.usesToken, "legacy profiles must preserve an existing Token")
        server.tokenEnabled = false
        try server.normalize()
        try expect(!server.usesToken && server.activeCredentialID == nil && server.credentialID != nil,
                   "disabled Token must retain credentials without making them available for connection")
        let json = try JSONSerialization.jsonObject(with: server.frpcConfiguration()) as! [String: Any]
        let auth = json["auth"] as! [String: Any]
        try expect(auth["tokenSource"] == nil && auth["token"] == nil, "disabled Token must never reach frpc configuration or stdin")
        let saved = try JSONDecoder().decode(Server.self, from: JSONEncoder().encode(server))
        try expect(saved == server && !saved.usesToken, "disabled Token must remain disabled after restart")
        var session = Session()
        session.begin(saved)
        try expect(session.logs.contains { $0.text == "未使用 Token。" }, "logs must report when no Token is used")
    }

    static func testValidation() throws {
        var input = Tunnel(name: "bad port", localPort: "65536", remote: "7000")
        try expectThrows("out-of-range local port") { try input.normalize() }
        input.localPort = "80"
        input.remote = "tcp://demo.test:8080"
        input.kind = .http
        try expectThrows("protocol, path, and port in an HTTP host") { try input.normalize() }
        input.kind = .tcp; input.remote = "0"
        try expectThrows("port zero") { try input.normalize() }

        var duplicate = Server(name: "Duplicate", host: "127.0.0.1", port: "7000", tunnels: [
            Tunnel(name: "one", localPort: "80", remote: "6100"),
            Tunnel(name: "two", kind: .tcp, localPort: "53", remote: "6100")
        ])
        try expectThrows("same protocol and remote port") { try duplicate.normalize() }
        duplicate.tunnels[1].remote = "6101"
        duplicate.tunnels[1].name = "one"
        try expectThrows("duplicate tunnel name") { try duplicate.normalize() }

        var endpoints = Server(name: "IPv6", host: "2001:db8::1", port: "7000", tunnels: [
            Tunnel(name: "ipv6", localHost: "2001:db8::2", localPort: "8080", remote: "6200")
        ])
        try endpoints.normalize()
        try expect(endpoints.address == "[2001:db8::1]:7000", "IPv6 server display should be bracketed")
        try expect(endpoints.tunnels[0].localAddress == "[2001:db8::2]:8080", "IPv6 local display should be bracketed")
    }

    static func testConnectionEvents() {
        let secret = UUID().uuidString
        let path = "/tmp/FRPLink-2A/frpc.json"
        var session = Session()
        session.phase = .starting
        let login = ClientMessage("2026-12-16 [I] [client/service.go:389] [runid] login to server success, get run id \(secret)", token: secret, configPath: path)
        session.receive(login)
        precondition(session.phase == .online, "successful login should update connection status")
        precondition(login.entry.text.contains("••••") && !login.entry.text.contains(secret), "runtime log must redact token")
        precondition(!login.entry.text.contains(path), "runtime log must redact temporary configuration path")
        let caPath = "/Users/example/private/server-ca.pem"
        let tlsError = ClientMessage("[E] [client/service.go:380] [runid] connect to server error: x509: certificate signed by unknown authority at \(caPath)", token: secret, configPath: path, privatePaths: [caPath])
        precondition(tlsError.entry.text.contains("[CA 证书路径]") && !tlsError.entry.text.contains(caPath), "runtime log must redact selected local CA path")
        session.receive(tlsError)
        precondition(session.lastError?.contains("证书验证失败") == true, "TLS verification errors should provide a actionable hint")
        let invalidName = ClientMessage("[W] [client/service.go:380] connect to server error: tls: failed to verify certificate: x509: An invalid certificate subject name was encountered.", token: secret, configPath: path)
        session.receive(invalidName)
        precondition(session.lastError?.contains("SAN") == true && session.lastError?.contains("关闭“验证服务端证书”") == true, "nameless default certificates should point to the optional verification setting")
        session.phase = .starting
        session.receive(ClientMessage("[W] [client/service.go:380] connect to server error: token in login doesn't match token from configuration", token: nil, configPath: path))
        precondition(session.lastError?.contains("未发送 Token") == true && session.lastError?.contains("auth.tokenSource") == true,
                     "empty-Token authentication failures must point to the server's actual loaded configuration")
        let tokenMismatch = ClientMessage("[W] [client/service.go:380] connect to server error: token in login doesn't match token from configuration", token: secret, configPath: path)
        session.receive(tokenMismatch)
        precondition(session.lastError?.contains("Token 与服务端实际配置不匹配") == true && session.lastError?.contains("未发送 Token") == false,
                     "configured-Token authentication failures must not claim the client sent an empty Token")
        session.receive(login)

        session.receive(ClientMessage("2026-12-16 [I] [client/control.go:174] [runid] [web] start proxy success", token: secret, configPath: path))
        session.receive(ClientMessage("2026-12-16 [W] [client/control.go:172] [runid] [busy] start error: port already used", token: secret, configPath: path))
        precondition(session.routes["web"] == .ready && session.routes["busy"] == .failed, "proxy status should distinguish successful and failed routes")
        precondition(session.logs.contains(where: { $0.text.contains("port already used") && $0.level == .warning }), "proxy conflict should be visible in logs")
        session.receive(ClientMessage("2026-12-16 [I] [client/service.go:369] [runid] try to connect to server...", token: secret, configPath: path))
        precondition(session.phase == .reconnecting && session.routes.isEmpty, "a restored connection should not reuse stale route statuses")
        session.receive(ClientMessage("2026-12-16 [I] [client/service.go:389] [runid] login to server success, get run id [runid]", token: secret, configPath: path))
        precondition(session.phase == .online && session.connectedAt != nil && session.routes.isEmpty, "a new login should start a fresh route-status snapshot")
        session.phase = .stopping
        session.finish(status: 0)
        precondition(session.phase == .offline && session.lastError == nil, "a requested stop should end offline")
    }

    static func testLibraryFile() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("FRPLink-core-test-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = LibraryFile(url: directory.appendingPathComponent("servers.json"))
        var library = Library(servers: [Server(name: "测试", host: "127.0.0.1", port: "7000",
                                               tunnels: [Tunnel(name: "tcp", localPort: "22", remote: "6022")])])
        library.selectedID = library.servers[0].id
        try library.normalize()
        try file.save(library)
        let restored = try file.load()
        try expect(restored == library, "save and load should preserve the selected profile and tunnel identifiers")
        try expect(String(decoding: try Data(contentsOf: file.url), as: UTF8.self).contains("selectedID"), "saved data should be readable JSON")
    }

    static func expect(_ condition: Bool, _ description: String) throws {
        if !condition { throw ClientError("检查失败：\(description)") }
    }

    static func expectThrows(_ description: String, _ operation: () throws -> Void) throws {
        do { try operation() } catch { return }
        throw ClientError("缺少预期的输入校验：\(description)")
    }
}
